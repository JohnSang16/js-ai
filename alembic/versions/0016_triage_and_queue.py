"""ai importance (spec 28) and a hand set queue order (spec 31)

Revision ID: 0016
Revises: 0015
"""

import sqlalchemy as sa

from alembic import op

revision = "0016"
down_revision = "0015"
branch_labels = None
depends_on = None

COLS = (
    ("ai_importance", sa.Integer),
    ("ai_reason", sa.Text),
    ("ai_title_hash", sa.String),
    ("manual_rank", sa.Integer),
)


def upgrade() -> None:
    for name, kind in COLS:
        op.add_column("tasks", sa.Column(name, kind, nullable=True))


def downgrade() -> None:
    for name, _ in COLS:
        op.drop_column("tasks", name)
