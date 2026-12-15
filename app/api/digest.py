"""GET /digest: the daily brief. Hard deadlines only, capped at seven, plus the standing lines."""

from pathlib import Path
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel
from sqlalchemy import select

from app import activity
from app.api.today import _warnings, iso
from app.auth import require_token
from app.clock import Clock, get_clock
from app.digest import (
    auto_plan,
    read_identity,
    read_lines,
    read_plan_from_vault,
    read_why_from_vault,
    set_plan_item,
    write_focus_to_vault,
)
from app.llm.explain import format_due
from app.models import Event, Task
from app.priority.engine import Config, EventView, TaskView, rank
from app.sources.gmail import NO_DEADLINE
from app.sources.vault_checkout import resolved_vault_path

router = APIRouter(dependencies=[Depends(require_token)])
CAP = 7


def _note(w: dict) -> str:
    src = (w.get("source") or "a source").replace("_", " ")
    if w["code"] == "SOURCE_STALE":
        return f"{src} is out of date"
    if w["code"] == "SYNC_ERROR":
        return f"{src} failed its last sync"
    return w.get("detail") or w["code"].lower()


@router.get("/digest")
def digest(request: Request, clock: Clock = Depends(get_clock)):
    st, now = request.app.state.settings, clock.now()
    tz = ZoneInfo(st.user_timezone)
    cfg = Config(
        st.user_timezone,
        st.work_start,
        st.work_end,
        st.default_effort_minutes,
        stale_overdue_days=st.stale_overdue_days,
    )
    with request.app.state.session_factory() as db:
        tasks = db.scalars(select(Task).where(Task.status == "open")).all()
        events = db.scalars(select(Event).where(Event.status != "cancelled")).all()
        result = rank(
            [
                TaskView(
                    t.id,
                    t.due_at,
                    t.effort_minutes,
                    t.importance or t.ai_importance,  # spec 28: mine wins
                    t.created_at,
                    t.status,
                    t.snoozed_until,
                    t.needs_review,
                    t.manual_rank,
                    t.source == "reminders",  # spec 31: reminders never lead unless I place them
                )
                for t in tasks
            ],
            [EventView(e.start_at, e.end_at, e.busy, e.status) for e in events],
            now,
            cfg,
        )
        by_id = {t.id: t for t in tasks}
        top_tasks = [  # spec 31: unplaced reminders stay out of the built plan too
            (r.task_id, by_id[r.task_id].title)
            for r in result.ranked
            if by_id[r.task_id].source != "reminders" or by_id[r.task_id].manual_rank is not None
        ][:3]
        dated = [by_id[r.task_id] for r in result.ranked if by_id[r.task_id].due_at]
        # spec 15: an OA invite with no stated deadline is do first, never given an invented date
        dated = [t for t in tasks if t.source == "gmail" and t.due_at is None] + dated
        notes = [_note(w) for w in _warnings(db, now, st.stale_after_hours, 0)]
        if result.stale_ids:
            n = len(result.stale_ids)
            notes.append(
                f"{n} overdue item{'s' if n != 1 else ''} older than "
                f"{st.stale_overdue_days} days hidden"
            )
    vault_path = resolved_vault_path(st)
    lines = read_lines(vault_path)
    today = now.astimezone(tz).date().isoformat()
    plan = read_plan_from_vault(vault_path, today)
    if not plan["logged"]:
        plan = auto_plan(events, top_tasks, now, tz)  # spec 26
    past = dated[CAP - 1].due_at if len(dated) > CAP else None
    past = past.astimezone(tz) if past else None
    return {
        "date": today,
        "generated_at": iso(now),
        "mantra": lines.get("mantra"),
        "vision": lines.get("vision"),
        # edits land in the real vault first, so read focus there when it is set
        "focus": read_lines(st.obsidian_vault_path).get("focus", lines.get("focus"))
        if st.obsidian_vault_path
        else lines.get("focus"),
        "why": read_why_from_vault(vault_path),
        "identity": read_identity(vault_path),
        "plan": plan,
        "deadlines": [
            {
                "id": t.id,
                "title": t.title,
                "due_at": iso(t.due_at) if t.due_at else None,
                "due_local": format_due(iso(t.due_at), st.user_timezone)
                if t.due_at
                else NO_DEADLINE,
            }
            for t in dated[:CAP]
        ],
        "overflow": max(0, len(dated) - CAP),
        "overflow_after": f"{past:%a %b} {past.day}" if past else None,
        "notes": notes,
    }


class FocusIn(BaseModel):
    items: list[str]


@router.put("/digest/focus")
def put_focus(body: FocusIn, request: Request, clock: Clock = Depends(get_clock)):
    """Rewrites the FOCUS line in the real vault, never the read only checkout."""
    st = request.app.state.settings
    path = st.obsidian_vault_path or resolved_vault_path(st)
    items = [i[:200] for i in body.items[:10]]
    write_focus_to_vault(path, items)
    activity.record(
        request.app.state.session_factory, clock.now(), "focus", "focus set: " + "; ".join(items)
    )
    return {"focus": read_lines(path).get("focus")}


class PlanTickIn(BaseModel):
    done: bool


@router.put("/digest/plan/{index}")
def tick_plan(index: int, body: PlanTickIn, request: Request, clock: Clock = Depends(get_clock)):
    """Spec 26: tick a plan item in the real vault. A built plan is written down first, and
    ticking one of its tasks also marks that task done."""
    st = request.app.state.settings
    path = st.obsidian_vault_path or resolved_vault_path(st)
    plan = digest(request, clock)["plan"]
    if not 0 <= index < len(plan["items"]):
        raise HTTPException(404, "no such plan item")
    today = clock.now().astimezone(ZoneInfo(st.user_timezone)).date().isoformat()
    f = Path(path) / "personal/today-plan.md"
    text = f.read_text() if f.is_file() else None
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(set_plan_item(text, today, plan["items"], index, body.done))
    task_id = plan["items"][index].get("task_id")
    src = ""
    with request.app.state.session_factory() as db:
        if task_id and (t := db.get(Task, task_id)):
            src = f" ({activity.label(t.source)})"
            if body.done:
                t.status, t.locally_done, t.updated_at = "done", True, clock.now()
                db.commit()
    verb = "ticked" if body.done else "unticked"
    activity.record(
        request.app.state.session_factory,
        clock.now(),
        "plan_tick",
        f"{verb} plan: {plan['items'][index]['text']}{src}",
    )
    return {"index": index, "done": body.done}
