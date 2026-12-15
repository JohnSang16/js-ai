"""check in streak and vision board on the backend (spec 27)

Revision ID: 0015
Revises: 0014
"""

import sqlalchemy as sa

from alembic import op

revision = "0015"
down_revision = "0014"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "daily_checkin",
        sa.Column("checked_in", sa.Boolean, nullable=False, server_default="0"),
    )
    op.create_table(
        "vision_photos",
        sa.Column("id", sa.Integer, primary_key=True),
        sa.Column("file", sa.String, nullable=False),
        sa.Column("caption", sa.Text, nullable=False, server_default=""),
        sa.Column("created_at", sa.DateTime, nullable=False),
    )


def downgrade() -> None:
    op.drop_table("vision_photos")
    op.drop_column("daily_checkin", "checked_in")
