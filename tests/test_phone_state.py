"""Spec 27: the check in streak and the vision board live on the backend."""

from datetime import UTC, date, datetime, timedelta

import pytest
from fastapi.testclient import TestClient

from app.clock import FixedClock, get_clock
from app.config import Settings
from app.db import Base
from app.main import create_app

NOW = datetime(2026, 11, 19, 15, 0, tzinfo=UTC)  # Thu 10:00 New York
TODAY = date(2026, 11, 19)
H = {"Authorization": "Bearer tok"}
JPEG = b"\xff\xd8\xff\xe0" + b"x" * 100 + b"\xff\xd9"


@pytest.fixture
def c(tmp_path):
    st = Settings(
        _env_file=None,
        api_token="tok",
        database_url=f"sqlite:///{tmp_path}/t.db",
        vision_dir=str(tmp_path / "vision"),
    )
    a = create_app(st, sources={})
    Base.metadata.create_all(a.state.session_factory.kw["bind"])
    a.dependency_overrides[get_clock] = lambda: FixedClock(NOW)
    return TestClient(a)


def day(n: int) -> str:
    return (TODAY - timedelta(days=n)).isoformat()


def streak(c) -> int:
    return c.get("/checkin/today", headers=H).json()["streak"]


def test_ac27_1_checked_in_is_saved_for_today(c):
    assert c.get("/checkin/today", headers=H).json()["checked_in"] is False
    c.put("/checkin/today", headers=H, json={"checked_in": True})
    assert c.get("/checkin/today", headers=H).json()["checked_in"] is True


def test_ac27_2_streak_counts_back_and_stops_at_a_gap(c):
    assert streak(c) == 0
    c.post("/checkin/backfill", headers=H, json={"days": [day(1), day(2), day(4)]})
    assert streak(c) == 2  # yesterday and the day before, today not done yet, gap at day 3
    c.put("/checkin/today", headers=H, json={"checked_in": True})
    assert streak(c) == 3


def test_ac27_2_streak_is_zero_after_a_missed_yesterday(c):
    c.post("/checkin/backfill", headers=H, json={"days": [day(2), day(3)]})
    assert streak(c) == 0


def test_ac27_3_backfill_ignores_repeats_and_refuses_future(c):
    c.post("/checkin/backfill", headers=H, json={"days": [day(1)]})
    assert c.post("/checkin/backfill", headers=H, json={"days": [day(1)]}).status_code == 200
    assert streak(c) == 1
    future = (TODAY + timedelta(days=1)).isoformat()
    assert c.post("/checkin/backfill", headers=H, json={"days": [future]}).status_code == 422


def test_ac27_4_vision_photo_round_trip(c, tmp_path):
    r = c.post("/vision?caption=japan", headers={**H, "Content-Type": "image/jpeg"}, content=JPEG)
    assert r.status_code == 200
    pid = r.json()["id"]
    assert c.get("/vision", headers=H).json() == [{"id": pid, "caption": "japan"}]
    assert c.get(f"/vision/{pid}", headers=H).content == JPEG
    c.patch(f"/vision/{pid}", headers=H, json={"caption": "tokyo"})
    assert c.get("/vision", headers=H).json()[0]["caption"] == "tokyo"
    assert c.delete(f"/vision/{pid}", headers=H).status_code == 204
    assert c.get("/vision", headers=H).json() == []
    assert list((tmp_path / "vision").iterdir()) == []


def test_ac27_4_photos_keep_upload_order(c):
    ids = [
        c.post("/vision", headers={**H, "Content-Type": "image/jpeg"}, content=JPEG).json()["id"]
        for _ in range(3)
    ]
    assert [p["id"] for p in c.get("/vision", headers=H).json()] == ids


def test_ac27_5_refuses_non_jpeg_and_big_files(c):
    assert (
        c.post(
            "/vision", headers={**H, "Content-Type": "image/png"}, content=b"\x89PNG...."
        ).status_code
        == 422
    )
    big = b"\xff\xd8\xff" + b"x" * (2 * 1024 * 1024)
    assert (
        c.post("/vision", headers={**H, "Content-Type": "image/jpeg"}, content=big).status_code
        == 413
    )


def test_ac27_6_everything_needs_the_token(c):
    assert c.get("/vision").status_code == 401
    assert c.post("/checkin/backfill", json={"days": []}).status_code == 401
