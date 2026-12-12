from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from fastapi.testclient import TestClient
from sqlalchemy import select
from sqlalchemy.orm import sessionmaker

from app import admin
from app.database import get_db
from app.main import app
from app.models import Article, ExpeditionProgress, ExpeditionVisit, User
from conftest import account
from test_motivation import read
from test_motivation_sync import motivate
from workers import scheduler


TODAY = '/api/recommendations/today'
CHOICE = TODAY + '?choose_route_before_first=true'
REPORT = '/api/expedition-funnel'
ROUTE = 'digital-world'


def new_reader(client):
    registration = client.post('/api/auth/register', json={
        'email': 'new@example.com', 'password': 'correct-horse-123'})
    headers = {'Authorization': 'Bearer ' + registration.json()['access_token']}
    profile = client.get('/api/preferences', headers=headers).json()
    profile['choose_route_before_first'] = True
    assert client.patch('/api/preferences', headers=headers, json=profile).is_success
    return headers


def sync(client, headers, *operations):
    return client.post('/api/sync/operations', headers=headers, json={
        'operations': [], 'motivation_operations': list(operations)})


def test_scheduler_and_snapshots_wait_for_choice(client, monkeypatch):
    headers = new_reader(client)
    session = app.dependency_overrides[get_db]()
    db = next(session)
    monkeypatch.setattr(scheduler, 'SessionLocal', sessionmaker(db.get_bind()))
    scheduler.assign_daily()
    response = client.get(CHOICE, headers=headers)
    assert response.status_code == 409
    assert response.json()['detail']['code'] == 'initial_choice_required'
    snapshot = sync(client, headers).json()
    assert not snapshot['history'] and snapshot['motivation']['initial_choice_pending']
    assert set(snapshot['motivation']['capabilities']) >= {'initial_route_choice', 'expedition_visits'}
    db.get(Article, 'antikythera').available = False
    db.commit()
    unavailable, _ = motivate(client, headers, 'start_expedition', target=ROUTE)
    assert unavailable.json()['motivation']['initial_choice_pending']
    db.get(Article, 'antikythera').available = True
    db.commit()
    session.close()
    selected, _ = motivate(client, headers, 'start_expedition', target=ROUTE)
    assert not selected.json()['history']
    assert not selected.json()['motivation']['initial_choice_pending']
    assert motivate(client, headers, 'choose_personal')[0].json()['results'][0]['status'] == 'conflict'
    scheduler.assign_daily()
    assert client.get(CHOICE, headers=headers).json()['article']['id'] == 'antikythera'
    assert not client.get('/api/account/export', headers=headers).json()['expedition_visits']


def test_assignment_racing_route_choice_never_assigns_personal(client, monkeypatch):
    headers = new_reader(client)
    session = app.dependency_overrides[get_db]()
    monkeypatch.setattr(scheduler, 'SessionLocal', sessionmaker(next(session).get_bind()))
    session.close()
    with ThreadPoolExecutor(max_workers=1) as pool:
        scheduled = pool.submit(scheduler.assign_daily)
        choice, _ = motivate(client, headers, 'start_expedition', target=ROUTE)
        scheduled.result()
    assert choice.json()['results'][0]['status'] == 'applied'
    assert client.get(CHOICE, headers=headers).json()['article']['id'] == 'antikythera'
    assert len(sync(client, headers).json()['history']) == 1


def test_personal_choice_replay_and_profile_edit(client):
    headers = new_reader(client)
    response, op = motivate(client, headers, 'choose_personal')
    assert response.json()['results'] == sync(client, headers, op).json()['results']
    profile = response.json()['profile']
    profile['choose_route_before_first'] = True
    assert client.patch('/api/preferences', headers=headers, json=profile).is_success
    today = client.get(CHOICE, headers=headers).json()
    assert today['mode'] == 'personal' and today['motivation']['versions']['expedition'] == 1


def test_legacy_client_resolves_choice_and_rejects_stale_device(client):
    headers = new_reader(client)
    today = client.get(TODAY, headers=headers).json()
    assert not today['motivation']['initial_choice_pending']
    stale, _ = motivate(client, headers, 'start_expedition', target=ROUTE)
    assert stale.json()['results'][0]['status'] == 'conflict'
    assert client.get(CHOICE, headers=headers).json()['article'] == today['article']


def test_private_return_report_uses_event_order_and_current_reads(client, monkeypatch):
    headers = account(client)
    session = app.dependency_overrides[get_db]()
    db = next(session)
    monkeypatch.setattr(admin, 'engine', db.get_bind())
    monkeypatch.setenv('MARGO_ADMIN_PASSWORD', 'admin-test-password')
    dashboard = TestClient(admin.app)
    assert dashboard.get(REPORT).status_code == 401
    dashboard.auth = ('admin', 'admin-test-password')
    start = datetime(2025, 1, 1, 12, tzinfo=timezone.utc)

    def report(**filters):
        response = dashboard.get(REPORT, params={'expedition_id': ROUTE, **filters})
        assert response.status_code == 200, response.text
        return response.json()['expeditions'][0]

    def event(hours, action='visit_expedition'):
        return {'operation_id': str(uuid4()), 'action': action, 'base_version': 0,
                'target_id': ROUTE, 'occurred_at': (start + timedelta(hours=hours)).isoformat(),
                'timezone': 'Europe/Moscow'}

    assert report()['percent_of_chosen']['read'] is None
    sync(client, headers, event(0, 'start_expedition'))
    motivate(client, headers, 'start_expedition', target=ROUTE, version=1)
    assert report(start='2025-01-02')['chosen'] == 0
    assert report(end='2025-01-02')['chosen'] == 1
    read(client, headers, at=(start + timedelta(hours=1)).isoformat())
    sync(client, headers, event(2))
    read(client, headers, 'curated-steamengine', at=(start + timedelta(hours=25)).isoformat())
    assert report()['returned'] == 0
    visit = event(24)
    sync(client, headers, event(26), visit)
    assert sync(client, headers, visit).is_success
    assert sync(client, headers, dict(visit, timezone='UTC')).status_code == 409
    assert sync(client, headers, dict(event(1), occurred_at='2099-01-01T10:00:00Z')).status_code == 422
    assert report()['percent_of_previous'] == {'read': 100, 'returned': 100, 'continued': 100}
    profile = client.get('/api/preferences', headers=headers).json()
    client.patch('/api/preferences', headers=headers, json=dict(profile, timezone='Pacific/Auckland'))
    visits = client.get('/api/account/export', headers=headers).json()['expedition_visits']
    assert len(visits) == 2 and visits[1]['local_date'] == '2025-01-02'
    assert visits[1]['timezone'] == 'Europe/Moscow' and visits[1]['operation_id'] == visit['operation_id']
    read(client, headers, value=False, version=1)
    assert report()['returned'] == 0 and report()['continued'] == 0
    db.scalar(select(ExpeditionProgress)).tracked = False
    db.commit()
    assert report()['chosen'] == 0 and report()['legacy_starts'] == 1
    assert db.scalar(select(User.id))
    db.rollback()
    assert client.delete('/api/account', headers=headers).is_success
    assert not db.scalar(select(ExpeditionVisit.user_id))
    session.close()
