"""Persist reading days, expeditions and optional recall separately."""
from datetime import datetime
from zoneinfo import ZoneInfo

import sqlalchemy as sa
from alembic import op

revision = '0005'
down_revision = '0004'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('daily_continuations',
        sa.Column('user_id', sa.String(36), sa.ForeignKey('users.id', ondelete='CASCADE'), primary_key=True),
        sa.Column('local_date', sa.String(10), primary_key=True),
        sa.Column('recommendation_id', sa.String(36), sa.ForeignKey('daily_recommendations.id', ondelete='CASCADE'), nullable=False))
    op.create_table('reading_events',
        sa.Column('user_id', sa.String(36), sa.ForeignKey('users.id', ondelete='CASCADE'), primary_key=True),
        sa.Column('article_id', sa.String(60), sa.ForeignKey('articles.id'), primary_key=True),
        sa.Column('read_at', sa.String(40), nullable=False),
        sa.Column('local_date', sa.String(10), nullable=False),
        sa.Column('timezone', sa.String(80), nullable=False))
    op.create_table('motivation_states',
        sa.Column('user_id', sa.String(36), sa.ForeignKey('users.id', ondelete='CASCADE'), primary_key=True),
        sa.Column('weekly_goal', sa.Integer(), nullable=False, server_default='3'),
        sa.Column('active_expedition_id', sa.String(60)),
        sa.Column('goal_version', sa.Integer(), nullable=False, server_default='0'),
        sa.Column('expedition_version', sa.Integer(), nullable=False, server_default='0'))
    op.create_table('expedition_progress',
        sa.Column('user_id', sa.String(36), sa.ForeignKey('users.id', ondelete='CASCADE'), primary_key=True),
        sa.Column('expedition_id', sa.String(60), primary_key=True),
        sa.Column('started_at', sa.String(40), nullable=False),
        sa.Column('completed_at', sa.String(40)))
    op.create_table('review_states',
        sa.Column('user_id', sa.String(36), sa.ForeignKey('users.id', ondelete='CASCADE'), primary_key=True),
        sa.Column('question_id', sa.String(60), primary_key=True),
        sa.Column('answer', sa.Integer()), sa.Column('answered_at', sa.String(40)),
        sa.Column('due_at', sa.String(40), nullable=False),
        sa.Column('repetitions', sa.Integer(), nullable=False, server_default='0'),
        sa.Column('version', sa.Integer(), nullable=False, server_default='0'))
    connection = op.get_bind()
    events = sa.table('reading_events', *[sa.column(name) for name in
        ('user_id', 'article_id', 'read_at', 'local_date', 'timezone')])
    rows = connection.execute(sa.text('SELECT i.user_id, i.article_id, i.read_at, u.timezone '
                                      'FROM interactions i JOIN users u ON u.id=i.user_id '
                                      'WHERE i.read_at IS NOT NULL')).mappings()
    for row in rows:
        date = datetime.fromisoformat(row['read_at']).astimezone(ZoneInfo(row['timezone'])).date()
        connection.execute(events.insert().values(**dict(row), local_date=date.isoformat()))


def downgrade():
    for name in ('review_states', 'expedition_progress', 'motivation_states', 'reading_events', 'daily_continuations'):
        op.drop_table(name)
