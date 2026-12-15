"""Spec 29: ask chats live on the backend."""

import json
import logging
import uuid
from datetime import timedelta

from fastapi.testclient import TestClient

from app.clock import FixedClock, get_clock
from tests.test_today import NOW, H, build

SECRET = "my-private-question-text"


def chat(q):
    return {"id": str(uuid.uuid4()), "turns": [{"question": q}]}


def test_ac29_1_and_2_round_trip_newest_first_replace_delete(tmp_path):
    app = build(tmp_path)
    c = TestClient(app)
    a, b = chat("first"), chat("second")
    c.put(f"/chats/{a['id']}", headers=H, content=json.dumps(a))
    app.dependency_overrides[get_clock] = lambda: FixedClock(NOW + timedelta(minutes=1))
    c.put(f"/chats/{b['id']}", headers=H, content=json.dumps(b))
    assert c.get("/chats", headers=H).json() == [b, a]
    a["turns"].append({"question": "more"})
    app.dependency_overrides[get_clock] = lambda: FixedClock(NOW + timedelta(minutes=2))
    c.put(f"/chats/{a['id']}", headers=H, content=json.dumps(a))
    assert c.get("/chats", headers=H).json() == [a, b]
    assert c.delete(f"/chats/{b['id']}", headers=H).status_code == 204
    assert c.get("/chats", headers=H).json() == [a]


def test_ac29_3_too_big_refused(tmp_path):
    c = TestClient(build(tmp_path))
    big = json.dumps({"x": "y" * (1024 * 1024)})
    assert c.put(f"/chats/{uuid.uuid4()}", headers=H, content=big).status_code == 413


def test_ac29_4_chat_text_never_logged(tmp_path, caplog):
    c = TestClient(build(tmp_path))
    x = chat(SECRET)
    with caplog.at_level(logging.DEBUG):
        c.put(f"/chats/{x['id']}", headers=H, content=json.dumps(x))
        c.get("/chats", headers=H)
    assert SECRET not in caplog.text


def test_ac29_5_needs_the_token(tmp_path):
    c = TestClient(build(tmp_path))
    assert c.get("/chats").status_code == 401
    assert c.put(f"/chats/{uuid.uuid4()}", content="{}").status_code == 401
