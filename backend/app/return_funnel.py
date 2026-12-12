"""Cumulative progress for user/route pairs, by first confirmed start (UTC)."""
from sqlalchemy import and_, func, select

from .expedition_catalog import EXPEDITIONS
from .models import ExpeditionProgress, ExpeditionVisit, ReadingEvent
from .models import Article


def percent(count, total):
    return round(count * 100 / total, 2) if total else None


def route_counts(db, route, articles, start, end):
    progress = ExpeditionProgress
    cohort = select(progress.user_id, progress.started_at, progress.tracked).where(
        progress.expedition_id == route['id'])
    if start:
        cohort = cohort.where(progress.started_at >= start.isoformat())
    if end:
        cohort = cohort.where(progress.started_at < end.isoformat())
    cohort = cohort.cte()
    ids = [articles[key] for key in route['articles'] if key in articles]
    r = ReadingEvent
    # Event instants are normalized to ISO UTC when written. Local dates stay
    # frozen in the zones supplied with the individual reads and visits.
    reads = select(r.user_id, r.read_at, r.local_date, r.article_id,
                   func.row_number().over(partition_by=r.user_id,
                                          order_by=(r.read_at, r.article_id)).label('position')
                   ).join(cohort, cohort.c.user_id == r.user_id).where(
        cohort.c.tracked.is_(True), r.article_id.in_(ids), r.read_at > cohort.c.started_at).cte()
    v = ExpeditionVisit
    returns = select(v.user_id, func.min(v.occurred_at).label('first_return')).join(
        reads, reads.c.user_id == v.user_id).where(
            reads.c.position == 1, v.expedition_id == route['id'],
            v.occurred_at > reads.c.read_at, v.local_date > reads.c.local_date
        ).group_by(v.user_id).cte()
    # ReadingEvent has one row per user/article. A later read must be another stop.
    continued = select(reads.c.user_id).join(returns, returns.c.user_id == reads.c.user_id).where(
        reads.c.read_at > returns.c.first_return).distinct().cte()
    count = func.count()
    chosen, legacy, read, returned, more = db.execute(select(
        count.filter(cohort.c.tracked.is_(True)), count.filter(cohort.c.tracked.is_(False)),
        func.count(reads.c.user_id), func.count(returns.c.user_id), func.count(continued.c.user_id)
    ).select_from(cohort).outerjoin(reads, and_(reads.c.user_id == cohort.c.user_id, reads.c.position == 1))
      .outerjoin(returns, returns.c.user_id == cohort.c.user_id)
      .outerjoin(continued, continued.c.user_id == cohort.c.user_id)).one()
    return {
        'expedition_id': route['id'], 'legacy_starts': legacy,
        'chosen': chosen, 'read': read, 'returned': returned, 'continued': more,
        'percent_of_chosen': {'read': percent(read, chosen), 'returned': percent(returned, chosen),
                              'continued': percent(more, chosen)},
        'percent_of_previous': {'read': percent(read, chosen), 'returned': percent(returned, read),
                                'continued': percent(more, returned)},
    }


def expedition_funnel(db, expedition_id, start, end):
    routes = [route for route in EXPEDITIONS if not expedition_id or route['id'] == expedition_id]
    articles = {r.get('language', 'ru'): {} for r in routes}
    # The read-only admin role has column-level permissions.
    for key, lang, attribution in db.execute(select(Article.id, Article.language, Article.attribution)
                                             .where(Article.language.in_(articles))):
        articles[lang][key] = key
        if alias := (attribution or {}).get('catalog_id'):
            articles[lang][alias] = key
    return [route_counts(db, route, articles[route.get('language', 'ru')], start, end) for route in routes]
