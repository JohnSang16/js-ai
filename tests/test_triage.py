"""Spec 28: AI triage suggests importance, plain code still sorts."""

import json
from datetime import UTC, datetime

from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker

from app.db import Base
from app.llm.client import LlmResult
from app.models import LlmUsage, Task
from app.priority.engine import Config, TaskView, rank
from app.triage import run_triage

NOW = datetime(2026, 11, 19, 15, 0, tzinfo=UTC)


class FakeLlm:
    def __init__(self, answer=None):
        self.prompts, self.answer = [], answer

    def complete(self, prompt):
        self.prompts.append(prompt)
        ids = [t["id"] for t in json.loads(prompt.split("TASKS:\n", 1)[1])]
        out = (
            self.answer
            if self.answer is not None
            else json.dumps([{"id": i, "importance": 4, "reason": "matters"} for i in ids])
        )
        return LlmResult(out, 10, 5)


def db():
    e = create_engine("sqlite://")
    Base.metadata.create_all(e)
    return sessionmaker(e)()


def task(s, title, scope="a.md", importance=None):
    t = Task(
        source="reminders",
        scope=scope,
        source_ref=title,
        fingerprint=title,
        title=title,
        importance=importance,
        created_at=NOW,
        updated_at=NOW,
        last_seen_at=NOW,
    )
    s.add(t)
    s.commit()
    return t


def run(s, llm, budget=100_000):
    return run_triage(s, llm, NOW, "m", budget, ["Google prep"], ["cox/*"])


def test_ac28_1_scores_once_and_skips_unchanged():
    s, llm = db(), FakeLlm()
    t = task(s, "wash car")
    assert run(s, llm) == 1
    s.refresh(t)
    assert t.ai_importance == 4 and t.ai_reason == "matters"
    assert run(s, llm) == 0 and len(llm.prompts) == 1


def test_ac28_2_renamed_task_is_scored_again():
    s, llm = db(), FakeLlm()
    t = task(s, "wash car")
    run(s, llm)
    t.title = "wash the car today"
    s.commit()
    run(s, llm)
    assert len(llm.prompts) == 2


def test_ac28_3_private_tasks_never_sent():
    s, llm = db(), FakeLlm()
    task(s, "secret cox thing", scope="cox/x.md")
    task(s, "wash car")
    run(s, llm)
    assert "secret" not in llm.prompts[0] and "Google prep" in llm.prompts[0]


def test_ac28_4_bad_answers_change_nothing():
    for bad in (
        "not json",
        json.dumps([{"id": 999, "importance": 5, "reason": "x"}]),
        json.dumps([{"id": 1, "importance": 9, "reason": "x"}]),
    ):
        s = db()
        t = task(s, "wash car")
        run(s, FakeLlm(bad))
        s.refresh(t)
        assert t.ai_importance is None


def test_ac28_5_low_score_sinks_and_my_importance_wins():
    def view(t):
        return TaskView(t.id, None, None, t.importance or t.ai_importance, t.created_at)

    s = db()
    car, google, mine = (
        task(s, "wash car"),
        task(s, "google prep"),
        task(s, "my pick", importance=5),
    )
    car.ai_importance, google.ai_importance, mine.ai_importance = 1, 5, 1
    order = [
        r.task_id for r in rank([view(t) for t in (car, google, mine)], [], NOW, Config()).ranked
    ]
    assert order.index(google.id) < order.index(car.id)
    assert order.index(mine.id) < order.index(car.id)  # my 5 beats the AI's 1


def test_ac28_6_usage_logged_and_budget_respected():
    s, llm = db(), FakeLlm()
    task(s, "wash car")
    run(s, llm)
    assert s.query(LlmUsage).filter_by(purpose="triage").count() == 1
    task(s, "vacuum")
    assert run(s, llm, budget=1) == 0 and len(llm.prompts) == 1
