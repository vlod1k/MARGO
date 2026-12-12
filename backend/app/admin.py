"""Private, read-only operations interface served independently of the public API."""
import hashlib
import os
import secrets
import time
from datetime import date
from pathlib import Path

import httpx
from fastapi import Depends, FastAPI, HTTPException, Query
from fastapi.responses import FileResponse
from fastapi.security import HTTPBasic, HTTPBasicCredentials
from sqlalchemy import or_, select, text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.database import engine
from app.return_funnel import expedition_funnel
from app.models import Article, DailyRecommendation, Interaction, Subtopic, Topic, User
from workers.monitor import read_status
from workers.status import status_dir


ASSETS = Path(__file__).with_name('admin_assets')
# Explicit projections keep future schema fields private by default.
TABLES = {
    'users': (User, 'id email name language timezone reminder notifications onboarded interests created_at',
              'id email name language'),
    'articles': (Article, 'id wikipedia_page_id language title summary url classification_status '
                 'classification_version available minutes topics categories', 'id title language'),
    'topics': (Topic, 'slug name', 'slug name'),
    'subtopics': (Subtopic, 'slug topic_id name seed_categories', 'slug topic_id name'),
    'daily_recommendations': (DailyRecommendation, 'id user_id article_id recommendation_date score mode '
                              'explanation notification_sent_at', 'id user_id article_id recommendation_date'),
    'interactions': (Interaction, 'user_id article_id feedback saved read_at version', 'user_id article_id feedback'),
}

basic = HTTPBasic(auto_error=False, realm='MARGO Admin')


def require_admin(credentials: HTTPBasicCredentials | None = Depends(basic)):
    password = os.getenv('MARGO_ADMIN_PASSWORD', '')
    if len(password) < 16:
        raise HTTPException(503, 'Доступ к админке не настроен')
    if credentials:
        supplied = hashlib.sha256(credentials.password.encode()).digest()
        expected = hashlib.sha256(password.encode()).digest()
        if secrets.compare_digest(supplied, expected) and credentials.username == 'admin':
            return
    raise HTTPException(401, 'Требуется вход', headers={'WWW-Authenticate': 'Basic realm="MARGO Admin"'})


app = FastAPI(
    title='MARGO Admin', docs_url=None, redoc_url=None, openapi_url=None,
    dependencies=[Depends(require_admin)],
)


@app.middleware('http')
async def protect_responses(request, call_next):
    response = await call_next(request)
    response.headers['Cache-Control'] = 'no-store'
    response.headers['X-Content-Type-Options'] = 'nosniff'
    response.headers['Referrer-Policy'] = 'no-referrer'
    response.headers['Content-Security-Policy'] = (
        "default-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'"
    )
    return response


@app.get('/api/expedition-funnel')
def funnel(expedition_id: str | None = None, start: date | None = None, end: date | None = None):
    """Filter first starts by UTC calendar dates, start inclusive and end exclusive."""
    if start and end and start >= end:
        raise HTTPException(422, 'Дата окончания должна быть позже даты начала')
    with Session(engine) as db:
        if engine.dialect.name == 'postgresql':
            db.execute(text('SET TRANSACTION READ ONLY'))
        return {'start': start, 'end': end, 'expeditions': expedition_funnel(db, expedition_id, start, end)}


@app.get('/')
def dashboard():
    return FileResponse(ASSETS / 'index.html', media_type='text/html')


@app.get('/assets/{name}')
def asset(name: str):
    media_type = {'admin.css': 'text/css', 'admin.js': 'text/javascript'}.get(name)
    if media_type is None:
        raise HTTPException(404)
    return FileResponse(ASSETS / 'assets' / name, media_type=media_type)


def read_rows(statement):
    with engine.connect() as connection:
        if connection.dialect.name == 'postgresql':
            connection.execute(text('SET TRANSACTION READ ONLY'))
        return [dict(row) for row in connection.execute(statement).mappings()]


def check_api(url):
    try:
        response = httpx.get(url, timeout=4, trust_env=False)
        if response.status_code == 200 and response.json() == {'status': 'ok', 'database': 'ok'}:
            return 'ok'
        if response.status_code == 503:
            return 'degraded'
    except (httpx.HTTPError, ValueError):
        pass
    return 'error'


def recorded_check(path, timestamp_key, maximum_age, now):
    report = read_status(path)
    if not isinstance(report, dict) or not isinstance(report.get('ok'), bool):
        return {'state': 'unknown'}
    ok = report['ok']
    timestamp = report.get(timestamp_key if ok else 'failed_at', report.get(timestamp_key))
    if type(timestamp) not in (int, float) or not 0 < timestamp <= now:
        return {'state': 'unknown' if ok else 'error'}
    return {'state': ('stale' if now - timestamp > maximum_age else 'ok') if ok else 'error',
            'timestamp': timestamp}


@app.get('/api/status')
def server_status():
    api = check_api(os.getenv('MARGO_ADMIN_HEALTH_URL', 'http://127.0.0.1:8000/health'))
    try:
        read_rows(select(User.id).limit(1))
        database = 'ok'
    except SQLAlchemyError:
        database = 'error'
    now = time.time()
    directory = status_dir()
    refill = os.getenv('WIKIMEDIA_USER_AGENT') and os.getenv('MARGO_CATALOG_AUTO_REFILL', 'true').lower() == 'true'
    return {'checked_at': now, 'checks': {
        'api': {'state': api},
        'database': {'state': database},
        'scheduler': recorded_check(directory / 'heartbeat.json', 'time', 120, now),
        'assign_daily': recorded_check(directory / 'assign_daily.json', 'time', 900, now),
        'replenish': (recorded_check(directory / 'replenish.json', 'time', 90000, now)
                      if refill else {'state': 'disabled'}),
        'backup': recorded_check(
            Path(os.getenv('MARGO_BACKUP_STATUS', '/backups/status.json')), 'verified_at', 90000, now),
    }}


@app.get('/api/tables')
def tables():
    return list(TABLES)


@app.get('/api/tables/{name}')
def browse_table(
    name: str, q: str = Query('', max_length=120),
    page: int = Query(1, ge=1, le=10_000), limit: int = Query(25, ge=1, le=100),
):
    if name not in TABLES:
        raise HTTPException(404, 'Таблица недоступна')
    model, projection, searchable = TABLES[name]
    columns = projection.split()
    statement = select(*(getattr(model, key) for key in columns)).order_by(*model.__table__.primary_key.columns)
    query = q.strip()
    if query:
        statement = statement.where(or_(
            *(getattr(model, key).icontains(query, autoescape=True) for key in searchable.split())
        ))
    try:
        rows = read_rows(statement.offset((page - 1) * limit).limit(limit + 1))
    except SQLAlchemyError:
        raise HTTPException(503, 'Не удалось прочитать таблицу') from None
    return {'columns': columns, 'rows': rows[:limit], 'has_more': len(rows) > limit and page < 10_000}
