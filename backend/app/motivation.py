"""Reading days, editorial journeys and optional recall, independent of votes."""
from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo
import hashlib
import json

from fastapi import HTTPException
from sqlalchemy import select

from .models import (Article, DailyContinuation, DailyRecommendation, ExpeditionProgress,
                     ExpeditionVisit, Interaction, MotivationState, ReadingEvent, ReviewState, SyncOperation)
from .expedition_catalog import EXPEDITIONS, QUESTIONS, READINGS


def utc_now():
    return datetime.now(timezone.utc)


def resolve_articles(db, language):
    result = {}
    query = select(Article)
    if language is not None:
        query = query.where(Article.language == language)
    for article in db.scalars(query).all():
        result[article.id] = article
        catalog_id = (article.attribution or {}).get('catalog_id')
        if catalog_id:
            result[catalog_id] = article
    return result


def record_reading(db, user, article_id, read_at, zone=None):
    if db.get(ReadingEvent, (user.id, article_id)):
        return
    instant = datetime.fromisoformat(read_at)
    zone = zone or user.timezone
    local_date = instant.astimezone(ZoneInfo(zone)).date().isoformat()
    db.add(ReadingEvent(user_id=user.id, article_id=article_id, read_at=read_at,
                        local_date=local_date, timezone=zone))
    db.flush()
    recommendation = db.scalar(select(DailyRecommendation).where(
        DailyRecommendation.user_id == user.id, DailyRecommendation.article_id == article_id))
    settings = db.get(MotivationState, user.id)
    route = next((route for route in EXPEDITIONS
                  if settings and route['id'] == settings.active_expedition_id), None)
    route_articles = resolve_articles(db, route.get('language', 'ru')) if route else {}
    in_route = route and any(route_articles.get(id) and route_articles[id].id == article_id for id in route['articles'])
    if recommendation and (recommendation.mode == 'expedition' or in_route):
        lock_continuation(db, user, recommendation, local_date)
    update_completions(db, user)


def lock_continuation(db, user, recommendation, local_date):
    existing = db.scalar(select(DailyRecommendation).where(
        DailyRecommendation.user_id == user.id, DailyRecommendation.recommendation_date == local_date))
    if existing is None and db.get(DailyContinuation, (user.id, local_date)) is None:
        db.add(DailyContinuation(user_id=user.id, local_date=local_date, recommendation_id=recommendation.id))
        db.flush()


def continuation_for(db, user, local_date):
    entry = db.get(DailyContinuation, (user.id, local_date))
    return db.get(DailyRecommendation, entry.recommendation_id) if entry else None


def known_article_ids(db, user):
    return set(db.scalars(select(Interaction.article_id).where(
        Interaction.user_id == user.id, Interaction.feedback == 'known')))


def remove_reading(db, user, article_id):
    event = db.get(ReadingEvent, (user.id, article_id))
    if event:
        db.delete(event)
        # A question cannot outlive an explicit correction of its source reading.
        for question in QUESTIONS.values():
            article = resolve_articles(db, question.get('language', 'ru')).get(question['catalog_id'])
            if article and article.id == article_id:
                review = db.get(ReviewState, (user.id, question['id']))
                if review:
                    db.delete(review)
        db.flush()
        update_completions(db, user)


def route_json(route, articles, read_ids, progress=None, known_ids=()):
    steps = []
    for catalog_id in route['articles']:
        article = articles.get(catalog_id)
        reading = READINGS.get(catalog_id, {}) if route.get('language', 'ru') == 'ru' else {}
        steps.append({'hook': reading.get('hook'), 'transition': reading.get('transition'),
                      'article_id': article.id if article else None,
                      'title': article.title if article else 'Материал временно недоступен',
                      'read': article is not None and article.id in read_ids,
                      'known': article is not None and article.id in known_ids,
                      'available': article is not None and article.available})
    completed = sum(step['read'] or step['known'] for step in steps)
    next_step = next((step for step in steps if not step['read'] and not step['known']), None)
    return {'id': route['id'], 'title': route['title'], 'description': route['description'],
            'language': route.get('language', 'ru'), 'steps': steps, 'completed': completed, 'total': len(steps),
            'available': all(step['available'] for step in steps),
            'next_article': next_step, 'enrolled': progress is not None,
            'started_at': progress.started_at if progress else None,
            'completed_at': progress.completed_at if progress else None}


def update_completions(db, user):
    read_ids = set(db.scalars(select(ReadingEvent.article_id).where(ReadingEvent.user_id == user.id)))
    known_ids = known_article_ids(db, user)
    routes = {route['id']: route for route in EXPEDITIONS}
    for progress in db.scalars(select(ExpeditionProgress).where(ExpeditionProgress.user_id == user.id)):
        route = routes.get(progress.expedition_id)
        if route is None:
            continue
        articles = resolve_articles(db, route.get('language', 'ru'))
        state = route_json(route, articles, read_ids, progress, known_ids)
        done = state['completed'] == state['total']
        progress.completed_at = (progress.completed_at or utc_now().isoformat()) if done else None


def motivation_snapshot(db, user, instant=None):
    instant = instant or utc_now()
    today = instant.astimezone(ZoneInfo(user.timezone)).date()
    week_start = today - timedelta(days=today.weekday())
    week_end = week_start + timedelta(days=7)
    events = db.scalars(select(ReadingEvent).where(ReadingEvent.user_id == user.id)
                        .order_by(ReadingEvent.read_at, ReadingEvent.article_id)).all()
    settings = db.get(MotivationState, user.id)
    read_ids = {event.article_id for event in events}
    progress = {p.expedition_id: p for p in db.scalars(select(ExpeditionProgress)
                .where(ExpeditionProgress.user_id == user.id))}
    articles = resolve_articles(db, user.language)
    routes = sorted(EXPEDITIONS, key=lambda route: -len(set(route['topics']) & set(user.interests)))
    known_ids = known_article_ids(db, user)
    routes = [route_json(route, resolve_articles(db, route.get('language', 'ru')),
                        read_ids, progress.get(route['id']), known_ids) for route in routes]
    for route in routes:
        route['available'] = route['available'] and route['language'] == user.language
    active_id = settings.active_expedition_id if settings else None
    active = next((route for route in routes if route['id'] == active_id and route['language'] == user.language), None)
    reviews = []
    questions = []
    states = {state.question_id: state for state in db.scalars(select(ReviewState)
              .where(ReviewState.user_id == user.id))}
    by_article = {event.article_id: event for event in events}
    for question in QUESTIONS.values():
        article = articles.get(question['catalog_id'])
        if not question['approved'] or article is None:
            continue
        public = {**{key: question[key] for key in ('id', 'prompt', 'choices', 'correct_index', 'explanation', 'reading_version')},
                  'article_id': article.id, 'article_title': article.title, 'source': article.url}
        questions.append(public)
        if article.id not in read_ids:
            continue
        state = states.get(question['id'])
        source = by_article[article.id]
        local_read = datetime.fromisoformat(source.read_at).astimezone(ZoneInfo(source.timezone))
        due_at = state.due_at if state else (local_read + timedelta(days=3)).astimezone(timezone.utc).isoformat()
        reviews.append({**public,
                        'due_at': due_at, 'due': datetime.fromisoformat(due_at) <= instant,
                        'answer': state.answer if state else None,
                        'answered_at': state.answered_at if state else None,
                        'repetitions': state.repetitions if state else 0,
                        'version': state.version if state else 0})
    reviews.sort(key=lambda question: question['due_at'])
    return {'supported': True, 'weekly_goal': settings.weekly_goal if settings else 3,
            'capabilities': ['initial_route_choice', 'expedition_visits'],
            'initial_choice_pending': bool(settings and settings.initial_choice_pending),
            'week_start': week_start.isoformat(),
            'weekly_days': len({event.local_date for event in events
                                if week_start.isoformat() <= event.local_date < week_end.isoformat()}),
            'reading_events': [{'article_id': event.article_id, 'read_at': event.read_at,
                                'local_date': event.local_date, 'timezone': event.timezone} for event in events],
            'versions': {'goal': settings.goal_version if settings else 0,
                         'expedition': settings.expedition_version if settings else 0},
            'active_expedition': active, 'expeditions': routes, 'reviews': reviews, 'questions': questions}


def expedition_recommendation(db, user, local_date):
    state = db.get(MotivationState, user.id)
    if not state or not state.active_expedition_id:
        return None
    route = next((route for route in EXPEDITIONS if route['id'] == state.active_expedition_id), None)
    if route is None:
        return None
    if route.get('language', 'ru') != user.language:
        return None
    articles = resolve_articles(db, user.language)
    read_ids = set(db.scalars(select(ReadingEvent.article_id).where(ReadingEvent.user_id == user.id)))
    progress = route_json(route, articles, read_ids, known_ids=known_article_ids(db, user))
    if progress['completed'] == progress['total']:
        return None
    step = progress['next_article']
    if not step['available']:
        raise HTTPException(409, {'code': 'expedition_unavailable', 'message':
                            'Материал экспедиции временно недоступен. Можно выбрать другой маршрут.'})
    prior = db.scalar(select(DailyRecommendation).where(
        DailyRecommendation.user_id == user.id, DailyRecommendation.article_id == step['article_id']))
    if prior:
        lock_continuation(db, user, prior, local_date)
        return prior
    item = DailyRecommendation(user_id=user.id, article_id=step['article_id'],
                               recommendation_date=local_date, score=1.0, mode='expedition',
                               explanation=f'Остановка экспедиции «{route["title"]}»')
    db.add(item)
    db.flush()
    return item


def apply_motivation_operation(db, user, op):
    payload = op.model_dump(mode='json', exclude_none=True)
    fingerprint = hashlib.sha256(json.dumps(payload, sort_keys=True).encode()).hexdigest()
    key = (user.id, str(op.operation_id))
    prior = db.get(SyncOperation, key)
    if prior:
        if prior.payload_hash != fingerprint:
            raise HTTPException(409, 'operation_id уже использован с другим содержимым')
        return prior.result
    def finish(status, reason=None):
        result = {'operation_id': str(op.operation_id), 'status': status}
        if reason:
            result['reason'] = reason
        db.add(SyncOperation(user_id=user.id, operation_id=str(op.operation_id),
                            payload_hash=fingerprint, result=result))
        db.flush()
        return result
    state = db.get(MotivationState, user.id)
    if state is None:
        state = MotivationState(user_id=user.id, weekly_goal=3, goal_version=0, expedition_version=0)
        db.add(state)
        db.flush()
    status = 'applied'
    if op.action == 'visit_expedition':
        # A queued visit can arrive after switching routes or changing zones.
        if db.get(ExpeditionProgress, (user.id, op.target_id)) is None:
            return finish('conflict', 'expedition_unavailable')
        instant = op.occurred_at.astimezone(timezone.utc)
        day = instant.astimezone(ZoneInfo(op.timezone)).date().isoformat()
        visit = db.get(ExpeditionVisit, (user.id, op.target_id, day))
        if visit is None:
            db.add(ExpeditionVisit(user_id=user.id, expedition_id=op.target_id,
                                   local_date=day, timezone=op.timezone,
                                   occurred_at=instant.isoformat(), operation_id=str(op.operation_id)))
        elif instant < datetime.fromisoformat(visit.occurred_at):
            # Keep the first view of the day regardless of delivery order.
            visit.occurred_at = instant.isoformat()
            visit.operation_id = str(op.operation_id)
            visit.timezone = op.timezone
    elif op.action in ('goal', 'start_expedition', 'choose_personal'):
        field = 'goal_version' if op.action == 'goal' else 'expedition_version'
        if op.base_version != getattr(state, field):
            status = 'conflict'
        elif op.action == 'goal':
            state.weekly_goal = op.value
            state.goal_version += 1
        elif op.action == 'choose_personal':
            if not state.initial_choice_pending:
                return finish('conflict')
            state.initial_choice_pending = False
            state.expedition_version += 1
        else:
            route = next((route for route in EXPEDITIONS if route['id'] == op.target_id), None)
            if route is None:
                raise HTTPException(422, 'Экспедиция не найдена')
            articles = resolve_articles(db, user.language)
            if route.get('language', 'ru') != user.language or not all(articles.get(id) and articles[id].available for id in route['articles']):
                return finish('conflict', 'expedition_unavailable')
            state.active_expedition_id = route['id']
            state.initial_choice_pending = False
            state.expedition_version += 1
            if db.get(ExpeditionProgress, (user.id, route['id'])) is None:
                db.add(ExpeditionProgress(user_id=user.id, expedition_id=route['id'],
                                          started_at=op.occurred_at.astimezone(timezone.utc).isoformat()))
            db.flush()
            update_completions(db, user)
    else:
        question = QUESTIONS.get(op.target_id)
        if question is None and op.target_id + '-v2' in QUESTIONS:
            return finish('conflict', 'question_unavailable')
        if question is None:
            raise HTTPException(422, 'Проверенный вопрос не найден')
        if op.action == 'answer' and not 0 <= op.value < len(question['choices']):
            raise HTTPException(422, 'Неизвестный вариант ответа')
        if not question['approved']:
            return finish('conflict', 'question_unavailable')
        article = resolve_articles(db, question.get('language', 'ru')).get(question['catalog_id'])
        if article is None or db.get(ReadingEvent, (user.id, article.id)) is None:
            return finish('conflict', 'source_unread')
        review = db.get(ReviewState, (user.id, question['id']))
        version = review.version if review else 0
        if op.base_version != version:
            status = 'conflict'
        else:
            if review is None:
                review = ReviewState(user_id=user.id, question_id=question['id'], repetitions=0, version=0)
                db.add(review)
            local = op.occurred_at.astimezone(ZoneInfo(op.timezone or user.timezone))
            if op.action == 'answer':
                days = 3 if review.repetitions == 0 else 7
                review.answer = op.value
                review.answered_at = op.occurred_at.astimezone(timezone.utc).isoformat()
                review.repetitions += 1
                due = local + timedelta(days=days)
            else:
                tomorrow = local.date() + timedelta(days=1)
                due = datetime(tomorrow.year, tomorrow.month, tomorrow.day, tzinfo=local.tzinfo)
            review.due_at = due.astimezone(timezone.utc).isoformat()
            review.version += 1
    return finish(status)
