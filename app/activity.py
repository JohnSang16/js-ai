"""Spec 32: what I did in the app, appended to one vault file behind a moving bookmark."""

import re
import subprocess
import threading
from datetime import UTC, datetime, time, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

from sqlalchemy import select

from app.models import ActivityEvent

FILE = "daily-agent-logs/activity.md"
BOOKMARK_RE = re.compile(r"<!-- js ai bookmark: pushed through (\S+) \((.+?)\) -->\n?")
NIGHTLY = time(23, 55)
SOURCES = {"obsidian": "vault", "gmail": "email", "icollege": "iCollege", "reminders": "reminders"}
_lock = threading.Lock()  # ponytail: one process, one lock; nightly and "push now" never overlap


def label(source: str | None) -> str:
    return SOURCES.get(source or "", source or "app")


def record(session_factory, now: datetime, kind: str, text: str) -> None:
    with session_factory() as db:
        db.add(ActivityEvent(ts=now, kind=kind, text=text[:300]))
        db.commit()


def last_push(text: str | None) -> datetime | None:
    m = BOOKMARK_RE.search(text or "")
    return datetime.fromisoformat(m.group(1)) if m else None


def append_push(text, events, now, tz: ZoneInfo, how: str) -> str:
    """Old text kept as is, new lines under date headers, the bookmark moved to the end."""
    last = last_push(text)
    body = BOOKMARK_RE.sub("", text) if text else "# js ai activity\n"
    headers = re.findall(r"^## (\S+)", body, re.M)
    current = headers[-1] if headers else None
    rows = []
    if last:
        d, today = last.astimezone(tz).date() + timedelta(days=1), now.astimezone(tz).date()
        while d < today:
            rows.append((d.isoformat(), f"- missed push on {d.isoformat()}"))
            d += timedelta(days=1)
    for ts, line in events:
        lt = ts.astimezone(tz)
        rows.append((lt.date().isoformat(), f"- {lt:%H:%M} {line}"))
    out = body.rstrip("\n")
    for day, line in rows:
        if day != current:
            out += f"\n\n## {day}"
            current = day
        out += "\n" + line
    stamp = now.astimezone(UTC).isoformat().replace("+00:00", "Z")
    return out + f"\n\n<!-- js ai bookmark: pushed through {stamp} ({how}) -->\n"


def nightly_due(last: datetime | None, now: datetime, tz: ZoneInfo) -> bool:
    if last is None:
        return True
    local, prev = now.astimezone(tz), last.astimezone(tz)
    if prev.date() < local.date() - timedelta(days=1):
        return True  # the Mac was off or asleep: catch up now
    cutoff = datetime.combine(local.date(), NIGHTLY, tz)
    return local >= cutoff and prev < cutoff


def _git(vault: Path, *args: str) -> None:
    subprocess.run(["git", *args], cwd=vault, check=True, capture_output=True, text=True)


def _busy(vault: Path) -> bool:
    """A rebase, merge or detached HEAD in the vault is mine to finish; stay out."""
    g = vault / ".git"
    detached = subprocess.run(
        ["git", "symbolic-ref", "-q", "HEAD"], cwd=vault, capture_output=True
    ).returncode
    return detached != 0 or any(
        (g / n).exists() for n in ("rebase-merge", "rebase-apply", "MERGE_HEAD")
    )


def push(vault_path: str, session_factory, now: datetime, tz: ZoneInfo, how: str) -> dict:
    """Spec 32: the only git write this app makes, and only to this one file."""
    if not vault_path:
        raise FileNotFoundError("OBSIDIAN_VAULT_PATH is not set")
    vault = Path(vault_path)
    f = vault / FILE
    with _lock:
        if _busy(vault):
            return {
                "actions": 0,
                "pushed": False,
                "busy": True,
            }  # mid rebase or merge: never commit into that
        text = f.read_text() if f.is_file() else None
        last = last_push(text)
        with session_factory() as db:
            q = select(ActivityEvent).order_by(ActivityEvent.ts, ActivityEvent.id)
            if last:
                q = q.where(ActivityEvent.ts > last)
            events = [(e.ts, e.text) for e in db.scalars(q)]
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(append_push(text, events, now, tz, how))
        day = now.astimezone(tz).date().isoformat()
        _git(vault, "add", FILE)
        _git(
            vault, "commit", "-q", "-m", f"docs(personal): log js ai activity for {day}", "--", FILE
        )
        try:
            _git(vault, "push", "-q")
        except subprocess.CalledProcessError:
            try:
                _git(vault, "pull", "-q", "--rebase", "--autostash")
                _git(vault, "push", "-q")
            except subprocess.CalledProcessError:
                return {
                    "actions": len(events),
                    "pushed": False,
                }  # committed; the next push carries it
    return {"actions": len(events), "pushed": True}


def nightly_tick(settings, session_factory, clock) -> None:
    tz, f = ZoneInfo(settings.user_timezone), Path(settings.obsidian_vault_path) / FILE
    now = clock.now()
    if nightly_due(last_push(f.read_text() if f.is_file() else None), now, tz):
        local = now.astimezone(tz)
        how = "nightly" if local.time() >= NIGHTLY else "catch up"
        try:
            push(settings.obsidian_vault_path, session_factory, now, tz, how)
        except (OSError, subprocess.CalledProcessError):
            pass  # tried again next minute
