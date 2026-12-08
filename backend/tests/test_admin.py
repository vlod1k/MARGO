import re
import time
from urllib.parse import urljoin

from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session

from app import admin
from app.database import Base
from app.models import User
from workers.alerts import atomic_json


def test_admin_requires_separate_credentials(monkeypatch):
    monkeypatch.delenv('MARGO_ADMIN_PASSWORD', raising=False)
    with TestClient(admin.app) as client:
        assert client.get('/').status_code == 503
        monkeypatch.setenv('MARGO_ADMIN_PASSWORD', 'admin-test-password')
        assert client.get('/').status_code == 401
        assert client.get('/api/status').status_code == 401
        assert client.get('/api/tables', auth=('admin', 'wrong')).status_code == 401
        response = client.get('/', auth=('admin', 'admin-test-password'))
        assert response.status_code == 200
        assert response.headers['cache-control'] == 'no-store'
        references = re.findall(r'(?:src|href)="([^"]+\.(?:js|css))"', response.text)
        assert len(references) == 2
        for reference in references:
            assert not reference.startswith('/')
            assert (admin.ASSETS / reference).is_file()
            asset_url = urljoin(str(response.url), reference)
            assert client.get(asset_url, auth=('admin', 'admin-test-password')).status_code == 200


def test_admin_search_pagination_and_column_allowlist(tmp_path, monkeypatch):
    engine = create_engine(f'sqlite:///{tmp_path / "admin.db"}')
    Base.metadata.create_all(engine)
    with Session(engine) as db:
        db.add_all([
            User(id='1', email='one@example.com', name='A%lice', password_hash='private-hash'),
            User(id='2', email='two@example.com', name='Alice', password_hash='private-hash'),
        ])
        db.commit()
    monkeypatch.setattr(admin, 'engine', engine)
    monkeypatch.setenv('MARGO_ADMIN_PASSWORD', 'admin-test-password')
    with TestClient(admin.app) as client:
        client.auth = ('admin', 'admin-test-password')
        assert 'sessions' not in client.get('/api/tables').json()
        first = client.get('/api/tables/users?limit=1').json()
        assert first['has_more'] and first['rows'][0]['id'] == '1'
        second = client.get('/api/tables/users?limit=1&page=2').json()
        assert not second['has_more'] and second['rows'][0]['id'] == '2'
        filtered = client.get('/api/tables/users', params={'q': '%'}).json()
        assert [row['id'] for row in filtered['rows']] == ['1']
        assert 'password_hash' not in first['columns']
        assert 'private-hash' not in str(first)
        assert client.get('/api/tables/sessions').status_code == 404
        assert client.get('/api/tables/users?limit=101').status_code == 422
        assert client.post('/api/tables/users', json={'name': 'Changed'}).status_code == 405
    engine.dispose()


def test_status_handles_stale_failed_and_invalid_reports(tmp_path, monkeypatch):
    monkeypatch.setenv('MARGO_ADMIN_PASSWORD', 'admin-test-password')
    monkeypatch.setenv('MARGO_SCHEDULER_STATUS_DIR', str(tmp_path))
    monkeypatch.setenv('MARGO_BACKUP_STATUS', str(tmp_path / 'backup.json'))
    atomic_json(tmp_path / 'heartbeat.json', {'ok': True, 'time': time.time() - 300})
    atomic_json(tmp_path / 'assign_daily.json', [])
    atomic_json(tmp_path / 'backup.json', {'ok': False, 'failed_at': time.time(), 'secret': 'private'})
    engine = create_engine(f'sqlite:///{tmp_path / "empty.db"}')
    monkeypatch.setattr(admin, 'engine', engine)
    monkeypatch.setattr(admin, 'check_api', lambda _: 'ok')
    with TestClient(admin.app) as client:
        client.auth = ('admin', 'admin-test-password')
        response = client.get('/api/status')
        assert response.status_code == 200
        checks = response.json()['checks']
        assert checks['api']['state'] == 'ok'
        assert checks['database']['state'] == 'error'
        assert checks['scheduler']['state'] == 'stale'
        assert checks['assign_daily']['state'] == 'unknown'
        assert checks['backup']['state'] == 'error'
        assert 'private' not in response.text
    engine.dispose()
