"""Read the standing lines for the daily brief from the vault, at request time. Nothing personal
is stored in this repo. Missing files simply leave the field empty."""

import re
from pathlib import Path


def _read(vault_path: str, rel: str) -> str | None:
    if not vault_path:
        return None
    p = Path(vault_path) / rel
    try:
        return p.read_text(errors="replace") if p.is_file() else None
    except OSError:
        return None


def read_lines(vault_path: str) -> dict[str, str]:
    """`_meta/digest-lines.md` holds lines like `MANTRA: ...` and `VISION: ...`."""
    text = _read(vault_path, "_meta/digest-lines.md")
    out: dict[str, str] = {}
    for line in (text or "").splitlines():
        m = re.match(r"^([A-Z]+):\s*(.+)$", line.strip())
        if m:
            out[m.group(1).lower()] = m.group(2).strip()
    return out


def read_why(text: str | None) -> dict | None:
    """The newest `## <date>` entry of `personal/reflections.md`, in John's own words."""
    if not text:
        return None
    body = text.split("\n---", 1)[-1]  # entries live below the header's rule
    entries = re.split(r"(?m)^##\s+", body)[1:]
    for entry in reversed(entries):
        head, _, rest = entry.partition("\n")
        answer = rest.strip()
        if answer:
            m = re.search(r"\d{4}-\d{2}-\d{2}", head)
            return {"date": m.group(0) if m else head.strip(), "text": answer}
    return None


def read_why_from_vault(vault_path: str) -> dict | None:
    return read_why(_read(vault_path, "personal/reflections.md"))


def read_identity(vault_path: str) -> list[str]:
    """Every `IDENTITY:` line in `_meta/digest-lines.md`, in file order, verbatim."""
    text = _read(vault_path, "_meta/digest-lines.md")
    return [m.group(1).strip() for m in re.finditer(r"(?m)^IDENTITY:\s*(.+)$", text or "")]


def read_plan(text: str | None, today: str) -> dict:
    """Items under today's `## YYYY-MM-DD` heading in `personal/today-plan.md`."""
    items: list[dict] = []
    for section in re.split(r"(?m)^##\s+", text or "")[1:]:
        head, _, body = section.partition("\n")
        if head.strip().startswith(today):
            for m in re.finditer(r"(?m)^\s*[-*]\s+\[([ xX])\]\s+(.+)$", body):
                items.append({"text": m.group(2).strip(), "done": m.group(1) in "xX"})
            break
    return {"logged": bool(items), "items": items}


def auto_plan(events, top_tasks: list[tuple[int, str]], now, tz) -> dict:
    """Spec 26: today's timed events (max 4, start order) then the top 3 task titles."""
    today = now.astimezone(tz).date()
    todays = sorted(
        (
            e
            for e in events
            if not e.all_day
            and e.status != "cancelled"
            and e.start_at.astimezone(tz).date() == today
        ),
        key=lambda e: e.start_at,
    )[:4]
    items = [
        {
            "text": f"{e.start_at.astimezone(tz):%-I:%M %p}".lower() + f" {e.title}",
            "done": e.end_at <= now,
        }
        for e in todays
    ] + [{"text": t, "done": False, "task_id": i} for i, t in top_tasks[:3]]
    return (
        {"logged": False, "items": items, "auto": True} if items else {"logged": False, "items": []}
    )


def set_plan_item(text: str | None, today: str, items: list[dict], index: int, done: bool) -> str:
    """Tick or untick one item of today's plan. With no section for today yet, today's
    items (the built plan) are written down first, replacing older days (the file is
    overwritten each day by design)."""
    text = text or "# Today's plan\n"
    if not read_plan(text, today)["logged"]:
        head = re.split(r"(?m)^##\s+", text)[0].rstrip()
        lines = "\n".join(f"- [{'x' if i['done'] else ' '}] {i['text']}" for i in items)
        text = f"{head}\n\n## {today}\n\n{lines}\n"
    out, n, inside = [], -1, False
    for line in text.split("\n"):
        if line.startswith("## "):
            inside = line[3:].strip().startswith(today)
        m = re.match(r"^(\s*[-*]\s+\[)([ xX])(\]\s+.+)$", line) if inside else None
        if m:
            n += 1
            if n == index:
                line = f"{m.group(1)}{'x' if done else ' '}{m.group(3)}"
        out.append(line)
    if index > n:
        raise IndexError(index)
    return "\n".join(out)


def read_plan_from_vault(vault_path: str, today: str) -> dict:
    return read_plan(_read(vault_path, "personal/today-plan.md"), today)


def write_focus(text: str | None, items: list[str]) -> str:
    """Replace the `FOCUS:` line (items joined by ` | `), or append one. Everything else stays."""
    clean = [i.replace("|", "/").strip() for i in items if i.strip()]
    line = f"FOCUS: {' | '.join(clean)}" if clean else ""
    text = text or ""
    if re.search(r"(?m)^FOCUS:.*$", text):
        return re.sub(r"(?m)^FOCUS:.*\n?", (line + "\n") if line else "", text, count=1)
    return text.rstrip("\n") + ("\n" + line + "\n" if line else "\n")


def write_focus_to_vault(vault_path: str, items: list[str]) -> None:
    if not vault_path:
        raise FileNotFoundError("OBSIDIAN_VAULT_PATH is not set")
    p = Path(vault_path) / "_meta/digest-lines.md"
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(write_focus(_read(vault_path, "_meta/digest-lines.md"), items))


if __name__ == "__main__":
    src = "# lines\nMANTRA: m\nFOCUS: a | b\nVISION: v\n"
    out = write_focus(src, ["x", "y|z", " "])
    assert "FOCUS: x | y/z\n" in out and "MANTRA: m" in out and "VISION: v" in out
    assert "FOCUS" not in write_focus(src, [])
    assert write_focus("MANTRA: m\n", ["q"]).endswith("FOCUS: q\n")
    print("ok")
