"""Small editorial routes through existing cards. The first 13 v2 questions were approved on 2026-12-12.

Publication is explicit: a reviewer must verify the source and explanation and
add the reviewed version to APPROVED_IDS.
"""

import json
from pathlib import Path

EXPEDITIONS = (
    {'id': 'digital-world', 'title': 'От механизма к цифровому миру',
     'description': 'Как устройства расширяли наши возможности: от бронзовых шестерёнок до спутников.',
     'topics': ['history', 'technology', 'programming'],
     'articles': ['antikythera', 'curated-steamengine', 'turing', 'curated-transistor', 'curated-gps']},
    {'id': 'nature-connections', 'title': 'Невидимые связи природы',
     'description': 'Грибные сети, союзы организмов, энергия света и путешествие воды.',
     'topics': ['biology', 'nature'],
     'articles': ['mycelium', 'curated-symbiosis', 'curated-photosynthesis', 'curated-watercycle']},
    {'id': 'travelling-knowledge', 'title': 'Знания, которые путешествуют',
     'description': 'Как письменность, торговые пути и технологии передают идеи за пределы своего времени.',
     'topics': ['history', 'languages', 'geography', 'space', 'literature'],
     'articles': ['rosetta', 'silkroad', 'curated-gutenberg', 'voyager']},
)

READINGS = json.loads(Path(__file__).with_name('readings.json').read_text('utf8'))

# Explicit approval applies only to the reviewed question version.
APPROVED_IDS = frozenset({
    'recall-antikythera-v2',
    'recall-curated-steamengine-v2',
    'recall-turing-v2',
    'recall-curated-transistor-v2',
    'recall-curated-gps-v2',
    'recall-mycelium-v2',
    'recall-curated-symbiosis-v2',
    'recall-curated-photosynthesis-v2',
    'recall-curated-watercycle-v2',
    'recall-rosetta-v2',
    'recall-silkroad-v2',
    'recall-curated-gutenberg-v2',
    'recall-voyager-v2',
})
QUESTIONS = {}
for catalog_id, reading in READINGS.items():
    question = reading.pop('question', None)
    if question:
        key = f'recall-{catalog_id}-v2'
        QUESTIONS[key] = dict(question, id=key, catalog_id=catalog_id,
                              reading_version=reading['version'], approved=key in APPROVED_IDS)


def reading_for(article):
    if article.language == 'ru':
        return READINGS.get((article.attribution or {}).get('catalog_id') or article.id)
