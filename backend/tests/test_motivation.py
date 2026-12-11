from datetime import datetime, timedelta, timezone
from uuid import uuid4

from conftest import account


def read(client, headers, article='antikythera', *, value=True, version=0, at=None):
    operation = {'operation_id': str(uuid4()), 'article_id': article, 'field': 'read',
                 'value': value, 'base_version': version}
    if value:
        operation['read_at'] = at or datetime.now(timezone.utc).isoformat()
    response = client.post('/api/sync/operations', headers=headers, json={'operations': [operation]})
    assert response.status_code == 200, response.text
    return response.json()


def test_reading_counts_distinct_days_and_deduplicates_an_article(client):
    headers = account(client)
    first = read(client, headers)['motivation']
    assert first['weekly_goal'] == 3
    assert first['weekly_days'] == 1
    assert len(first['reading_events']) == 1
    repeated = read(client, headers, version=1)['motivation']
    assert len(repeated['reading_events']) == 1
    second = read(client, headers, 'aurora')['motivation']
    assert second['weekly_days'] == 1
    assert len(second['reading_events']) == 2


def test_explicit_unread_corrects_the_reading_journal(client):
    headers = account(client)
    read(client, headers)
    corrected = read(client, headers, value=False, version=1)['motivation']
    assert corrected['reading_events'] == []
    assert corrected['weekly_days'] == 0


def test_recorded_local_date_survives_timezone_change(client):
    headers = account(client)
    state = read(client, headers, at='2026-12-01T22:30:00+00:00')['motivation']
    assert state['reading_events'][0]['local_date'] == '2026-12-02'
    profile = client.get('/api/preferences', headers=headers).json()
    profile['timezone'] = 'America/Los_Angeles'
    assert client.patch('/api/preferences', headers=headers, json=profile).status_code == 200
    updated = client.get('/api/library', headers=headers).json()['motivation']
    assert updated['reading_events'][0]['local_date'] == '2026-12-02'
    assert updated['reading_events'][0]['timezone'] == 'Europe/Moscow'


def test_previous_week_does_not_count_towards_this_week(client):
    headers = account(client)
    old = (datetime.now(timezone.utc) - timedelta(days=14)).isoformat()
    state = read(client, headers, at=old)['motivation']
    assert state['weekly_days'] == 0
    assert len(state['reading_events']) == 1


def test_existing_readings_count_in_routes_without_being_assigned_again(client):
    headers = account(client)
    state = read(client, headers)['motivation']
    route = next(route for route in state['expeditions'] if route['id'] == 'digital-world')
    assert route['completed'] == 1
    assert route['steps'][0]['read'] is True
    assert route['steps'][1]['article_id'] == 'curated-steamengine'
    assert state['active_expedition'] is None


def test_accounts_never_share_reading_events(client):
    headers = account(client)
    read(client, headers)
    other = account(client, 'other@example.com')
    state = client.get('/api/library', headers=other).json()['motivation']
    assert state['reading_events'] == []
    assert state['weekly_days'] == 0
