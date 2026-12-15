"""Spec 31: a queue I can reorder by hand."""

from datetime import date

from fastapi.testclient import TestClient

from app.schemas import TaskIn
from app.tasks_sync import sync_tasks
from tests.test_today import NOW, NY, H, build


def setup(tmp_path):
    app = build(tmp_path)
    with app.state.session_factory() as db:
        sync_tasks(
            db,
            "obsidian",
            "a.md",
            [
                TaskIn(title="A", scope="a.md", source_ref="A", due_date=date(2026, 11, 17)),
                TaskIn(title="B", scope="a.md", source_ref="B", due_date=date(2026, 11, 18)),
                TaskIn(title="C", scope="a.md", source_ref="C", due_date=date(2026, 11, 19)),
                TaskIn(title="D", scope="a.md", source_ref="D"),
            ],
            NOW,
            NY,
        )
    c = TestClient(app)
    ids = {i["title"]: i["id"] for i in c.get("/today", headers=H).json()["ranked"]}
    return c, ids


def titles(c):
    return [i["title"] for i in c.get("/today", headers=H).json()["ranked"]]


def test_ac31_1_my_order_leads_and_sets_the_top(tmp_path):
    c, ids = setup(tmp_path)
    assert titles(c) == ["A", "B", "C", "D"]
    c.put("/queue", headers=H, json={"ids": [ids["D"], ids["B"]]})
    j = c.get("/today", headers=H).json()
    assert [i["title"] for i in j["ranked"]] == [
        "D",
        "B",
        "A",
        "C",
    ]  # AC31.2: rest keep their order
    assert j["top_task"]["title"] == "D" and j["ranked"][0]["placed"] is True


def test_ac31_3_back_to_auto(tmp_path):
    c, ids = setup(tmp_path)
    c.put("/queue", headers=H, json={"ids": [ids["C"]]})
    c.delete("/queue", headers=H)
    assert titles(c) == ["A", "B", "C", "D"]


def test_ac31_4_unknown_ids_ignored_and_token_needed(tmp_path):
    c, ids = setup(tmp_path)
    assert c.put("/queue", headers=H, json={"ids": [9999, ids["C"]]}).status_code == 200
    assert titles(c)[0] == "C"
    assert c.put("/queue", json={"ids": []}).status_code == 401


def test_ac31_5_reminders_never_lead_unless_placed(tmp_path):
    c, ids = setup(tmp_path)
    c.post(
        "/ingest/reminders",
        headers=H,
        json={"reminders": [{"id": "r1", "title": "R", "completed": False, "due": "2026-11-16"}]},
    )
    t = titles(c)
    assert t[0] == "A" and t[-1] == "R"  # due soonest, still last: it is a reminder
    rid = next(i["id"] for i in c.get("/today", headers=H).json()["ranked"] if i["title"] == "R")
    c.put("/queue", headers=H, json={"ids": [rid]})
    assert titles(c)[0] == "R"


def test_ac31_6_only_reminders_means_no_number_one(tmp_path):
    app = build(tmp_path)
    c = TestClient(app)
    c.post(
        "/ingest/reminders",
        headers=H,
        json={"reminders": [{"id": "r1", "title": "R", "completed": False}]},
    )
    j = c.get("/today", headers=H).json()
    assert j["top_task"] is None and [i["title"] for i in j["ranked"]] == ["R"]
    rid = j["ranked"][0]["id"]
    c.put("/queue", headers=H, json={"ids": [rid]})
    assert c.get("/today", headers=H).json()["top_task"]["title"] == "R"
