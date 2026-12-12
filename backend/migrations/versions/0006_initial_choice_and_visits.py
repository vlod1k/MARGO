"""Opt-in first choice and explicit daily expedition visits."""
import sqlalchemy as sa
from alembic import op

revision = '0006'
down_revision = '0005'
branch_labels = None
depends_on = None


def upgrade():
    op.add_column('motivation_states', sa.Column('initial_choice_pending', sa.Boolean(),
                                                nullable=False, server_default=sa.false()))
    op.add_column('expedition_progress', sa.Column('tracked', sa.Boolean(),
                                                  nullable=False, server_default=sa.false()))
    op.create_table('expedition_visits',
        sa.Column('user_id', sa.String(36), sa.ForeignKey('users.id', ondelete='CASCADE'), primary_key=True),
        sa.Column('expedition_id', sa.String(60), primary_key=True),
        sa.Column('local_date', sa.String(10), primary_key=True),
        sa.Column('occurred_at', sa.String(40), nullable=False),
        sa.Column('timezone', sa.String(80), nullable=False),
        sa.Column('operation_id', sa.String(36), nullable=False))


def downgrade():
    op.drop_table('expedition_visits')
    op.drop_column('expedition_progress', 'tracked')
    op.drop_column('motivation_states', 'initial_choice_pending')
