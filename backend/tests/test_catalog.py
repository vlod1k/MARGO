from datetime import datetime, timedelta, timezone

import pytest
from sqlalchemy import create_engine, select, func
from sqlalchemy.orm import Session

from app.catalog import TOPICS, seed_catalog
from app.curated import entries
from app.database import Base
from app.models import Article, Interaction, User
from app.services import article_json, get_today
from ingestion.backfill_images import backfill
from ingestion.curated import import_curated
from ingestion.mediawiki import MediaWiki


@pytest.fixture
def db():
    engine = create_engine('sqlite://')
    Base.metadata.create_all(engine)
    with Session(engine) as session:
        yield session
    engine.dispose()


def response(titles, **extra):
    return {'query': {'pages': [dict(title=title, pageid=i + 100, ns=0,
        extract='Wikipedia introduction ' + title,
        fullurl='https://en.wikipedia.org/wiki/' + title.replace(' ', '_'))
        for i, title in enumerate(titles)], **extra}}


def test_bundled_catalog_is_balanced_and_restart_safe(db):
    seed_catalog(db)
    assert db.scalar(select(func.count()).select_from(Article)) == 116
    for language in ('ru', 'en'):
        rows = list(entries(language))
        assert len({row['id'] for row in rows}) == 100
        assert len({row['title'] for row in rows}) == 100
        assert {next(iter(row['topics'])) for row in rows[:20]} == set(TOPICS)
        assert all(sum(topic in row['topics'] for row in rows) == 5 for topic in TOPICS)
    card = db.get(Article, 'curated-pompeii')
    card.summary = 'Previously imported introduction'
    db.commit()
    seed_catalog(db)
    assert card.summary == 'Previously imported introduction'
    assert db.scalar(select(func.count()).select_from(Article)) == 116


def test_three_months_of_recommendations_without_repeats(db):
    seed_catalog(db)
    user = User(email='catalog@example.com', password_hash='test', onboarded=True, interests=['music'])
    db.add(user)
    db.commit()
    start = datetime(2026, 1, 1, 12, tzinfo=timezone.utc)
    cards = [get_today(db, user, start + timedelta(days=i)).article_id for i in range(90)]
    assert len(set(cards)) == 90


def test_standalone_readings_follow_import_identity_and_keep_answers_private(db):
    from app.expedition_catalog import EXPEDITIONS, QUESTIONS, READINGS

    seed_catalog(db)
    stops = {key for route in EXPEDITIONS for key in route['articles']}
    assert set(READINGS) == stops | {'curated-epistemology'}
    assert {q['catalog_id'] for q in QUESTIONS.values()} == stops
    assert {q['correct_index'] for q in QUESTIONS.values()} == {0, 1, 2}
    for key in READINGS:
        reading = article_json(db.get(Article, key))['reading']
        assert reading['paragraphs'] and reading['takeaway'] and reading['sources']
        assert 'question' not in reading and 'correct_index' not in reading
    card = Article(id='wiki-42', language='ru', attribution={'catalog_id': 'curated-epistemology'})
    assert article_json(card)['reading']['minutes'] == 2
    card.language = 'en'
    assert 'reading' not in article_json(card)


def test_rosetta_correction_repairs_existing_seed_without_replacing_imported_text(db):
    seed_catalog(db)
    card = db.get(Article, 'rosetta')
    card.summary = 'Одна надпись на трёх языках, открывшая путь к чтению древнеегипетской письменности.'
    db.commit()
    seed_catalog(db)
    assert 'двух языках' in card.summary
    assert 'трёх системах письма' in card.summary
    from app.expedition_catalog import QUESTIONS
    question = QUESTIONS['recall-rosetta-v2']
    assert 'трёх языках' not in ' '.join([*question['choices'], question['explanation']])
    assert 'Два языка' in question['choices'][question['correct_index']]
    card.summary = 'Отредактированный или импортированный текст с собственной атрибуцией'
    db.commit()
    seed_catalog(db)
    assert card.summary == 'Отредактированный или импортированный текст с собственной атрибуцией'


def test_import_redirect_preserves_id_feedback_and_reimport(db):
    seed_catalog(db)
    user = User(email='import@example.com', password_hash='test')
    db.add(user)
    db.flush()
    db.add(Interaction(user_id=user.id, article_id='curated-pompeii', saved=True))
    db.commit()

    class Wiki:
        def articles(self, titles):
            return {'query': {'normalized': [{'from': titles[0], 'to': 'Normalized'}],
                'redirects': [{'from': 'Normalized', 'to': 'Canonical'}],
                'pages': [dict(title='Canonical', pageid=42, ns=0, extract='Real introduction',
                    fullurl='https://ru.wikipedia.org/wiki/Canonical')]}}

    assert import_curated(db, Wiki(), limit=1)['updated'] == 1
    assert import_curated(db, Wiki(), limit=1)['updated'] == 1
    seed_catalog(db)
    assert db.scalar(select(func.count()).select_from(Article)) == 116
    card = db.get(Article, 'curated-pompeii')
    assert (card.title, card.wikipedia_page_id, card.summary) == ('Canonical', 42, 'Real introduction')
    assert card.attribution['license'].endswith('/by-sa/4.0/')
    assert db.get(Interaction, (user.id, card.id)).saved


def test_import_skips_missing_disambiguation_empty_and_nonarticle(db):
    class Wiki:
        def articles(self, titles):
            data = response(titles)
            pages = data['query']['pages']
            pages[0]['missing'] = True
            pages[1]['pageprops'] = {'disambiguation': ''}
            pages[2]['extract'] = '  '
            pages[3]['ns'] = 14
            return data

    result = import_curated(db, Wiki(), 'en', 4)
    assert len(result['skipped']) == 4
    assert result['created'] == result['updated'] == 0


def test_english_import_uses_batches_and_is_recommendable(db):
    seed_catalog(db)

    class Wiki:
        calls = []

        def articles(self, titles):
            offset = len(self.calls) * 20
            self.calls.append(titles)
            data = response(titles)
            for page in data['query']['pages']:
                page['pageid'] += offset
            return data

    wiki = Wiki()
    assert import_curated(db, wiki, 'en', 21)['created'] == 21
    assert list(map(len, wiki.calls)) == [20, 1]
    user = User(email='english@example.com', password_hash='test', language='en', onboarded=True)
    db.add(user)
    db.commit()
    assert db.get(Article, get_today(db, user).article_id).language == 'en'


def test_budget_failure_preserves_previous_batch(db):
    class Wiki:
        calls = 0

        def articles(self, titles):
            self.calls += 1
            if self.calls == 2:
                raise RuntimeError('Wikimedia request budget exhausted')
            return response(titles)

    with pytest.raises(RuntimeError, match='budget exhausted'):
        import_curated(db, Wiki(), 'en', 21)
    assert db.scalar(select(func.count()).select_from(Article)) == 20


def test_commons_image_metadata_belongs_to_the_selected_thumbnail(monkeypatch):
    import httpx

    requests = []

    def respond(request):
        requests.append(request.url)
        if request.url.host == 'ru.wikipedia.org':
            return httpx.Response(200, json={'query': {'pages': [
                {'title': 'Аврора', 'pageimage': 'Aurora.jpg'},
                {'title': 'Другой материал', 'pageimage': 'Other.jpg'},
            ]}})
        return httpx.Response(200, json={'query': {'pages': [{
            'title': 'File:Aurora.jpg', 'imageinfo': [{
                'thumburl': 'https://upload.wikimedia.org/wikipedia/commons/thumb/a/a0/Aurora.jpg/960px-Aurora.jpg',
                'descriptionurl': 'https://commons.wikimedia.org/wiki/File:Aurora.jpg',
                'extmetadata': {
                    'Artist': {'value': '<a href="https://example.com">A &amp; B</a>'},
                    'LicenseShortName': {'value': 'CC BY 4.0'},
                    'LicenseUrl': {'value': 'https://creativecommons.org/licenses/by/4.0/'},
                },
            }],
        }, {'title': 'File:Other.jpg', 'missing': True}]}})

    monkeypatch.setenv('WIKIMEDIA_USER_AGENT', 'MARGO test')
    monkeypatch.setattr('ingestion.mediawiki.time.sleep', lambda _: None)
    wiki = MediaWiki(budget=2)
    wiki.close()
    wiki.client = httpx.Client(transport=httpx.MockTransport(respond),
                              base_url='https://ru.wikipedia.org')
    try:
        pages = wiki.articles(['Аврора', 'Другой материал'])['query']['pages']
    finally:
        wiki.close()
    assert requests[0].params['pilicense'] == 'free'
    assert requests[1].host == 'commons.wikimedia.org'
    assert pages[0]['image_url'].endswith('960px-Aurora.jpg')
    assert pages[0]['image_attribution'] == {
        'credit': 'A & B',
        'source': 'https://commons.wikimedia.org/wiki/File:Aurora.jpg',
        'license': 'https://creativecommons.org/licenses/by/4.0/',
        'license_name': 'CC BY 4.0',
    }
    assert 'image_url' not in pages[1]


def test_seed_and_backfill_add_only_missing_images(db):
    seed_catalog(db)
    card = db.get(Article, 'aurora')
    original = article_json(card)
    assert original['attribution']['image']['credit'] == 'Ilya Dumin'
    assert original['image_url'].startswith('https://thumb.wikimedia.org/')
    card.summary = 'Existing summary'
    card.image_url = 'https://example.com/previous-image.jpg'
    new = Article(id='z-unillustrated', title='Other', summary='Preserve me',
                  url='https://ru.wikipedia.org/wiki/Other', attribution={'notice': 'Keep'})
    db.add(new)
    db.commit()

    class Wiki:
        remaining = 3

        def images(self, titles):
            assert titles == ['Other']
            return {'Other': {'image_url': original['image_url'],
                              'image_attribution': original['attribution']['image']}}

    assert backfill(db, Wiki(), 'ru', 10, after='z') == {
        'checked': 1, 'updated': 1, 'last_id': 'z-unillustrated',
    }
    assert article_json(new)['attribution']['notice'] == 'Keep'
    assert article_json(new)['image_url'] == original['image_url']
    assert new.summary == 'Preserve me'
    seed_catalog(db)
    assert (card.summary, card.image_url) == ('Existing summary', 'https://example.com/previous-image.jpg')
