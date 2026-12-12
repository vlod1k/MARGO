from datetime import datetime, timedelta, timezone
from uuid import uuid4

from conftest import account
from test_motivation import read


def motivate(client, headers, action, *, target=None, value=None, version=0, operation_id=None):
    operation = {'operation_id': operation_id or str(uuid4()), 'action': action,
                 'base_version': version, 'occurred_at': datetime.now(timezone.utc).isoformat()}
    if target is not None:
        operation['target_id'] = target
    if value is not None:
        operation['value'] = value
    response = client.post('/api/sync/operations', headers=headers,
                           json={'operations': [], 'motivation_operations': [operation]})
    return response, operation


def test_goal_sync_is_idempotent_and_stale_device_cannot_overwrite(client):
    headers = account(client)
    response, operation = motivate(client, headers, 'goal', value=5)
    assert response.status_code == 200, response.text
    assert response.json()['motivation']['weekly_goal'] == 5
    assert response.json()['results'][0]['status'] == 'applied'
    replay = client.post('/api/sync/operations', headers=headers,
                         json={'operations': [], 'motivation_operations': [operation]})
    assert replay.json()['motivation']['versions']['goal'] == 1
    stale, _ = motivate(client, headers, 'goal', value=2)
    assert stale.json()['results'][0]['status'] == 'conflict'
    assert stale.json()['motivation']['weekly_goal'] == 5
    assert stale.json()['motivation']['reading_events'] == []


def test_start_route_keeps_today_and_next_assignment_follows_real_preview(client):
    from app.database import get_db
    from app.main import app
    from app.models import User
    from app.services import get_today
    from sqlalchemy import select

    headers = account(client)
    today = client.get('/api/recommendations/today', headers=headers).json()
    started, _ = motivate(client, headers, 'start_expedition', target='digital-world')
    assert started.status_code == 200
    state = started.json()['motivation']['active_expedition']
    assert state['id'] == 'digital-world'
    assert client.get('/api/recommendations/today', headers=headers).json()['article']['id'] == today['article']['id']
    # Existing personal assignment can itself be the first stop. Finish it first.
    read(client, headers, today['article']['id'])
    preview = client.get('/api/library', headers=headers).json()['motivation']['active_expedition']['next_article']
    generator = app.dependency_overrides[get_db]()
    db = next(generator)
    try:
        user = db.scalar(select(User))
        tomorrow = datetime.now(timezone.utc) + timedelta(days=1)
        item = get_today(db, user, instant=tomorrow)
        db.commit()
        assert item.article_id == preview['article_id']
        assert item.mode == 'expedition'
        # A pause does not consume any more stops or duplicate assignments.
        later = get_today(db, user, instant=tomorrow + timedelta(days=3))
        assert later.id == item.id
    finally:
        generator.close()


def test_invalid_goal_or_route_cannot_be_silently_acknowledged(client):
    headers = account(client)
    for action, target, value in [('goal', None, 7), ('goal', None, True),
                                  ('start_expedition', 'missing', None)]:
        response, _ = motivate(client, headers, action, target=target, value=value)
        assert response.status_code == 422


def test_published_recall_is_optional_and_does_not_count_as_reading(client, monkeypatch):
    from app.expedition_catalog import QUESTIONS
    question = QUESTIONS['recall-antikythera-v2']
    monkeypatch.setitem(QUESTIONS, question['id'], {**question, 'approved': True})
    headers = account(client)
    premature, _ = motivate(client, headers, 'answer', target=question['id'], value=1)
    assert premature.status_code == 200
    assert premature.json()['results'][0]['status'] == 'conflict'
    state = read(client, headers)['motivation']
    assert len(state['reviews']) == 1
    answer, operation = motivate(client, headers, 'answer', target=question['id'], value=1)
    assert answer.status_code == 200, answer.text
    state = answer.json()['motivation']
    assert state['weekly_days'] == 1
    assert len(state['reading_events']) == 1
    assert state['reviews'][0]['answer'] == 1
    assert state['reviews'][0]['correct_index'] == 1
    assert state['reviews'][0]['explanation']
    assert state['reviews'][0]['repetitions'] == 1
    replay = client.post('/api/sync/operations', headers=headers,
                         json={'operations': [], 'motivation_operations': [operation]})
    assert replay.json()['motivation']['reviews'][0]['repetitions'] == 1
    deferred, _ = motivate(client, headers, 'defer', target=question['id'], version=1)
    assert deferred.json()['motivation']['reviews'][0]['version'] == 2
    assert deferred.json()['motivation']['weekly_days'] == 1
    invalid, _ = motivate(client, headers, 'answer', target=question['id'], value=99, version=2)
    assert invalid.status_code == 422


def test_approved_readings_offer_one_question_for_each_route_stop(client):
    headers = account(client)
    state = client.get('/api/library', headers=headers).json()['motivation']
    stops = {step['article_id'] for route in state['expeditions'] for step in route['steps']}
    assert len(state['questions']) == len(stops) == 13
    assert {q['article_id'] for q in state['questions']} == stops
    assert not state['reviews']
    assert len(read(client, headers)['motivation']['reviews']) == 1


def test_draft_questions_are_not_published_or_accepted(client, monkeypatch):
    from app.expedition_catalog import QUESTIONS
    monkeypatch.setitem(QUESTIONS['recall-antikythera-v2'], 'approved', False)
    headers = account(client)
    state = read(client, headers)['motivation']
    assert state['reviews'] == []
    response, _ = motivate(client, headers, 'answer', target='recall-antikythera-v2', value=0)
    assert response.status_code == 200
    assert response.json()['results'][0]['status'] == 'conflict'


def test_mixed_sync_rolls_back_reading_if_motivation_operation_is_invalid(client):
    headers = account(client)
    response = client.post('/api/sync/operations', headers=headers, json={
        'operations': [{'operation_id': str(uuid4()), 'article_id': 'antikythera',
                        'field': 'read', 'value': True, 'base_version': 0}],
        'motivation_operations': [{'operation_id': str(uuid4()), 'action': 'start_expedition',
                                   'target_id': 'missing', 'base_version': 0,
                                   'occurred_at': datetime.now(timezone.utc).isoformat()}]})
    assert response.status_code == 422
    state = client.get('/api/library', headers=headers).json()
    assert state['motivation']['reading_events'] == []
    assert state['interactions'] == []


def database_session():
    from app.database import get_db
    from app.main import app
    return app.dependency_overrides[get_db]()


def test_resumed_issue_stays_fixed_after_reading_and_switching_routes(client):
    from app.models import DailyRecommendation, User
    from sqlalchemy import select
    from zoneinfo import ZoneInfo
    headers = account(client)
    motivate(client, headers, 'start_expedition', target='digital-world')
    generator = database_session()
    db = next(generator)
    try:
        user = db.scalar(select(User))
        old_date = (datetime.now(ZoneInfo(user.timezone)).date() - timedelta(days=3)).isoformat()
        db.add(DailyRecommendation(user_id=user.id, article_id='antikythera',
            recommendation_date=old_date, score=1, mode='expedition', explanation='route'))
        db.commit()
    finally:
        generator.close()
    assert client.get('/api/recommendations/today', headers=headers).json()['article']['id'] == 'antikythera'
    read(client, headers)
    assert client.get('/api/recommendations/today', headers=headers).json()['article']['id'] == 'antikythera'
    motivate(client, headers, 'start_expedition', target='nature-connections', version=1)
    assert client.get('/api/recommendations/today', headers=headers).json()['article']['id'] == 'antikythera'


def test_offline_read_of_a_cached_route_issue_does_not_unlock_another_today(client):
    from app.models import DailyRecommendation, User
    from sqlalchemy import select
    from zoneinfo import ZoneInfo
    headers = account(client)
    motivate(client, headers, 'start_expedition', target='digital-world')
    generator = database_session()
    db = next(generator)
    try:
        user = db.scalar(select(User))
        yesterday = (datetime.now(ZoneInfo(user.timezone)).date() - timedelta(days=1)).isoformat()
        db.add(DailyRecommendation(user_id=user.id, article_id='antikythera',
            recommendation_date=yesterday, score=1, mode='expedition', explanation='route'))
        db.commit()
    finally:
        generator.close()
    read(client, headers)
    assert client.get('/api/recommendations/today', headers=headers).json()['article']['id'] == 'antikythera'


def test_language_change_preserves_collection_and_allows_ordinary_english_issue(client):
    from app.models import Article
    headers = account(client)
    motivate(client, headers, 'start_expedition', target='digital-world')
    for article in ['antikythera', 'curated-steamengine', 'turing', 'curated-transistor', 'curated-gps']:
        read(client, headers, article)
    collection = client.get('/api/library', headers=headers).json()['motivation']
    assert collection['active_expedition']['completed_at'] is not None
    profile = client.get('/api/preferences', headers=headers).json()
    assert client.patch('/api/preferences', headers=headers, json={**profile, 'language': 'en'}).status_code == 200
    generator = database_session()
    db = next(generator)
    try:
        db.add(Article(id='english-article', language='en', title='English discovery',
            summary='A new article', url='https://en.wikipedia.org/wiki/Example',
            topics={'history': 1}, available=True, classification_status='classified'))
        db.commit()
    finally:
        generator.close()
    today = client.get('/api/recommendations/today', headers=headers)
    assert today.status_code == 200, today.text
    assert today.json()['article']['id'] == 'english-article'
    state = read(client, headers, 'english-article')['motivation']
    route = next(route for route in state['expeditions'] if route['id'] == 'digital-world')
    assert route['completed_at'] is not None
    assert route['completed'] == 5
    assert state['active_expedition'] is None


def test_obsolete_answer_is_acknowledged_as_conflict_without_blocking_read_corrections(client, monkeypatch):
    from app.expedition_catalog import QUESTIONS
    question = QUESTIONS['recall-antikythera-v2']
    monkeypatch.setitem(QUESTIONS, question['id'], {**question, 'approved': True})
    headers = account(client)
    operations = [
        {'operation_id': str(uuid4()), 'article_id': 'antikythera', 'field': 'read', 'value': True, 'base_version': 0},
        {'operation_id': str(uuid4()), 'article_id': 'antikythera', 'field': 'read', 'value': False, 'base_version': 1},
        {'operation_id': str(uuid4()), 'article_id': 'aurora', 'field': 'saved', 'value': True, 'base_version': 0},
    ]
    answer = {'operation_id': str(uuid4()), 'action': 'answer', 'target_id': question['id'],
              'value': 0, 'base_version': 0, 'occurred_at': datetime.now(timezone.utc).isoformat()}
    response = client.post('/api/sync/operations', headers=headers,
        json={'operations': operations, 'motivation_operations': [answer]})
    assert response.status_code == 200, response.text
    assert response.json()['results'][-1]['status'] == 'conflict'
    assert response.json()['motivation']['reading_events'] == []
    assert next(item for item in response.json()['interactions'] if item['article_id'] == 'aurora')['saved'] is True


def test_known_stops_are_skipped_without_fabricating_reading_days(client):
    from app.database import get_db
    from app.main import app
    from app.models import User
    from app.services import get_today
    from sqlalchemy import select
    headers = account(client)
    response = client.post('/api/sync/operations', headers=headers, json={'operations': [{
        'operation_id': str(uuid4()), 'article_id': 'antikythera', 'field': 'feedback',
        'value': 'known', 'base_version': 0}]})
    assert response.status_code == 200
    started, _ = motivate(client, headers, 'start_expedition', target='digital-world')
    route = started.json()['motivation']['active_expedition']
    assert route['next_article']['article_id'] == 'curated-steamengine'
    assert route['steps'][0]['known'] is True
    assert route['steps'][0]['read'] is False
    assert started.json()['motivation']['weekly_days'] == 0
    generator = app.dependency_overrides[get_db]()
    db = next(generator)
    try:
        item = get_today(db, db.scalar(select(User)))
        assert item.article_id == 'curated-steamengine'
    finally:
        generator.close()


def test_initial_repeat_uses_three_calendar_days_across_daylight_saving(client, monkeypatch):
    from app.expedition_catalog import QUESTIONS
    question = QUESTIONS['recall-antikythera-v2']
    monkeypatch.setitem(QUESTIONS, question['id'], {**question, 'approved': True})
    headers = account(client)
    response = client.post('/api/sync/operations', headers=headers, json={'operations': [{
        'operation_id': str(uuid4()), 'article_id': 'antikythera', 'field': 'read',
        'value': True, 'base_version': 0, 'read_at': '2026-10-23T10:00:00+00:00',
        'read_timezone': 'Europe/Berlin'}]})
    assert response.status_code == 200
    due = response.json()['motivation']['reviews'][0]['due_at']
    assert datetime.fromisoformat(due) == datetime(2026, 10, 26, 11, tzinfo=timezone.utc)


def test_read_timezone_metadata_keeps_legacy_retry_fingerprint_and_original_date(client):
    headers = account(client)
    operation = {'operation_id': str(uuid4()), 'article_id': 'antikythera',
        'field': 'read', 'value': True, 'base_version': 0,
        'read_at': '2026-12-01T22:30:00Z', 'read_timezone': 'America/New_York'}
    first = client.post('/api/sync/operations', headers=headers, json={'operations': [operation]})
    assert first.status_code == 200
    # An older server parses the same outbox entry without the newly added metadata.
    legacy = {key: value for key, value in operation.items() if key != 'read_timezone'}
    replay = client.post('/api/sync/operations', headers=headers, json={'operations': [legacy]})
    assert replay.status_code == 200, replay.text
    assert replay.json()['results'] == first.json()['results']
    event = replay.json()['motivation']['reading_events'][0]
    assert event['timezone'] == 'America/New_York'
    assert event['local_date'] == '2026-12-01'


def test_imported_article_identity_and_temporarily_unavailable_stop(client):
    from app.models import Article
    headers = account(client)
    generator = database_session()
    db = next(generator)
    try:
        article = db.get(Article, 'antikythera')
        article.id = 'imported-antikythera'
        article.attribution = {**article.attribution, 'catalog_id': 'antikythera'}
        db.commit()
    finally:
        generator.close()
    started, _ = motivate(client, headers, 'start_expedition', target='digital-world')
    assert started.status_code == 200
    assert started.json()['motivation']['active_expedition']['next_article']['article_id'] == 'imported-antikythera'
    generator = database_session()
    db = next(generator)
    try:
        db.get(Article, 'imported-antikythera').available = False
        db.commit()
    finally:
        generator.close()
    response = client.get('/api/recommendations/today', headers=headers)
    assert response.status_code == 409
    assert response.json()['detail']['code'] == 'expedition_unavailable'
    assert client.get('/api/library', headers=headers).json()['motivation']['active_expedition']['completed'] == 0
