"""Spec 32: activity log pushed to the vault."""

import subprocess
from datetime import UTC, datetime
from zoneinfo import ZoneInfo

from app.activity import BOOKMARK_RE, append_push, last_push, nightly_due
from tests.test_queue import setup
from tests.test_today import H

NY = ZoneInfo("America/New_York")


def kinds(app):
    from app.models import ActivityEvent

    with app.state.session_factory() as db:
        return [e.kind for e in db.query(ActivityEvent).order_by(ActivityEvent.id)]


def test_ac32_1_actions_are_recorded_and_queue_is_not(tmp_path):
    c, ids = setup(tmp_path)
    c.put("/queue", headers=H, json={"ids": [ids["D"]]})
    c.delete("/queue", headers=H)
    c.post(f"/tasks/{ids['A']}/done?top=true&reminder=false", headers=H)
    c.put("/checkin/today", headers=H, json={"checked_in": True})
    app = c.app
    assert kinds(app) == ["done", "checkin"]
    from app.models import ActivityEvent

    with app.state.session_factory() as db:
        assert "A" in db.query(ActivityEvent).first().text
        assert "#1" in db.query(ActivityEvent).first().text


def test_ac32_2_phone_actions(tmp_path):
    c, _ = setup(tmp_path)
    assert (
        c.post(
            "/activity", headers=H, json={"kind": "eod_closed", "text": "log today closed"}
        ).status_code
        == 200
    )
    assert c.post("/activity", headers=H, json={"kind": "nope", "text": "x"}).status_code == 422
    assert kinds(c.app) == ["eod_closed"]


T0 = datetime(2026, 12, 15, 19, 0, tzinfo=UTC)  # 14:00 in NY


def test_ac32_3_push_appends_and_moves_bookmark():
    first = append_push(
        None, [(T0, "ticked plan: Netflix online assessment (gmail)")], T0, NY, "manual"
    )
    assert "## 2026-12-15" in first and "- 14:00 ticked plan: Netflix" in first
    later = datetime(2026, 12, 16, 4, 55, tzinfo=UTC)  # 23:55 NY
    second = append_push(first, [(later, "done: X (vault)")], later, NY, "nightly")
    assert second.startswith(first.split("<!--")[0].rstrip())  # old text kept
    assert len(BOOKMARK_RE.findall(second)) == 1 and second.rstrip().endswith("(nightly) -->")
    assert second.index("done: X") < second.index("<!--")
    assert second.count("## 2026-12-15") == 1  # same day, no repeated header
    assert last_push(second) == later


def test_ac32_4_empty_push_only_moves_bookmark():
    a = append_push(None, [(T0, "x")], T0, NY, "manual")
    b = append_push(a, [], T0.replace(hour=20), NY, "manual")
    assert b.replace(BOOKMARK_RE.search(b).group(0), "") == a.replace(
        BOOKMARK_RE.search(a).group(0), ""
    )


def test_ac32_5_missed_nights():
    a = append_push(None, [], T0, NY, "nightly")  # pushed on the 15th
    now = datetime(2026, 12, 18, 15, 0, tzinfo=UTC)
    b = append_push(a, [], now, NY, "catch up")
    assert "missed push on 2026-12-16" in b and "missed push on 2026-12-17" in b
    assert "missed push on 2026-12-15" not in b and "missed push on 2026-12-18" not in b


def test_ac32_7_nightly_due():
    pushed_today = datetime(2026, 12, 15, 15, 0, tzinfo=UTC)
    at = lambda h, m: datetime(2026, 12, 15, h, m, tzinfo=NY).astimezone(UTC)  # noqa: E731
    assert nightly_due(None, at(12, 0), NY)  # never pushed: catch up
    assert not nightly_due(pushed_today, at(23, 0), NY)
    assert nightly_due(
        pushed_today, at(23, 55), NY
    )  # the day's push was earlier: nightly still runs
    nightly_done = at(23, 55)
    assert not nightly_due(nightly_done, at(23, 58), NY)
    assert nightly_due(datetime(2026, 12, 14, 12, 0, tzinfo=UTC), at(23, 56), NY)
    assert nightly_due(datetime(2026, 12, 13, 12, 0, tzinfo=UTC), at(9, 0), NY)  # before yesterday
    assert not nightly_due(datetime(2026, 12, 14, 12, 0, tzinfo=UTC), at(9, 0), NY)


def git(*a, cwd):
    return subprocess.run(["git", *a], cwd=cwd, check=True, capture_output=True, text=True).stdout


def test_ac32_6_push_commits_only_the_file(tmp_path):
    remote, vault = tmp_path / "remote.git", tmp_path / "vault"
    git("init", "-q", "--bare", str(remote), cwd=tmp_path)
    git("clone", "-q", str(remote), str(vault), cwd=tmp_path)
    git("config", "user.email", "t@t", cwd=vault)
    git("config", "user.name", "t", cwd=vault)
    (vault / "a.md").write_text("a")
    git("add", "a.md", cwd=vault)
    git("commit", "-qm", "init", cwd=vault)
    git("push", "-q", "origin", "HEAD", cwd=vault)
    (vault / "other.md").write_text("mine, uncommitted")
    c, _ = setup(tmp_path)
    c.app.state.settings.obsidian_vault_path = str(vault)
    c.post("/activity", headers=H, json={"kind": "eod_closed", "text": "log today closed"})
    r = c.post("/activity/push", headers=H)
    assert r.status_code == 200, r.text
    assert "log today closed" in (vault / "daily-agent-logs/activity.md").read_text()
    assert git("log", "-1", "--name-only", "--format=", cwd=vault).split() == [
        "daily-agent-logs/activity.md"
    ]
    assert git("log", "-1", "--format=%s", "@{u}", cwd=vault).startswith("docs(personal)")
    assert "other.md" in git("status", "--short", cwd=vault)


def test_ac32_8_stays_out_of_a_rebase(tmp_path):
    from app.activity import push

    vault = tmp_path / "v"
    git("init", "-q", str(vault), cwd=tmp_path)
    git("config", "user.email", "t@t", cwd=vault)
    git("config", "user.name", "t", cwd=vault)
    (vault / "a").write_text("a")
    git("add", "a", cwd=vault)
    git("commit", "-qm", "a", cwd=vault)
    git("checkout", "-q", "--detach", cwd=vault)
    c, _ = setup(tmp_path)
    r = push(str(vault), c.app.state.session_factory, T0, NY, "manual")
    assert r["busy"] and not (vault / "daily-agent-logs").exists()
