"""Fill missing article covers without re-importing article content."""
import argparse

from sqlalchemy import select

from app.article_images import apply_article_image
from app.database import SessionLocal
from app.models import Article
from .mediawiki import MediaWiki


def backfill(db, wiki, language, limit, after=''):
    rows = db.execute(select(Article.id, Article.title).where(
        Article.language == language, Article.image_url.is_(None), Article.id > after,
    ).order_by(Article.id).limit(limit)).all()
    count = attempted = 0
    for offset in range(0, len(rows), 20):
        if wiki.remaining < 3:
            break
        batch = rows[offset:offset + 20]
        images = wiki.images(list(dict.fromkeys(row.title for row in batch)))
        matches = {row.id: row.title for row in batch if row.title in images}
        if matches:
            articles = db.scalars(select(Article).where(
                Article.id.in_(matches), Article.image_url.is_(None),
            ).order_by(Article.id).with_for_update())
            for article in articles:
                if article.title == matches[article.id]:
                    count += apply_article_image(article, images[article.title])
        db.commit()
        attempted += len(batch)
    return {'checked': attempted, 'updated': count, 'last_id': rows[attempted - 1].id if attempted else None}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--language', choices=('ru', 'en'), default='ru')
    parser.add_argument('--limit', type=int, default=200)
    parser.add_argument('--budget', type=int, default=50)
    parser.add_argument('--after', default='', help='Continue after a previous last_id')
    args = parser.parse_args()
    if not 1 <= args.limit <= 2000 or not 3 <= args.budget <= 10000:
        parser.error('limit 1..2000; budget 3..10000')
    wiki = MediaWiki(args.language, args.budget)
    try:
        with SessionLocal() as db:
            print(backfill(db, wiki, args.language, args.limit, args.after))
    finally:
        wiki.close()
