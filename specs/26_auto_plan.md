# 26: today's plan fills itself in

## Why
The plan card only shows what `/daily full` wrote under today's date in `personal/today-plan.md`. On days nobody ran it, the card is empty. A plan built from what the agent already knows is better than nothing.

## Behavior
1. When `personal/today-plan.md` has items under today's date, `GET /digest` returns them exactly as before. A written plan always wins.
2. When it has none, `plan` is built from:
   - today's timed calendar events (local date, not all day, not cancelled), in start order, at most 4, written as `"2:00 pm Lab"`. An event that has already ended is `done: true`.
   - then the top 3 tasks of the normal ranking (spec 03), by title, `done: false`.
3. A built plan carries `"auto": true` and `"logged": false`. The app labels it as coming from the calendar and tasks.
4. If there are no events and no tasks, the plan stays `{"logged": false, "items": []}`.
5. Plain code builds it. No LLM call.

## Added 2026-12-15: ticking items
6. `PUT /digest/plan/{index}` with `{"done": true|false}` ticks that item in `personal/today-plan.md` in the real vault.
7. Ticking an item of a built plan first writes the whole built plan under today's heading (older days in the file are replaced, as the file is overwritten daily by design), so it becomes a written plan from then on. Ticking one of its tasks also marks that task done.

## Acceptance criteria
- AC26.1 A dated plan in the vault is returned unchanged, with no `auto` key.
- AC26.2 With no plan for today, events come first in start order, then the top 3 ranked tasks.
- AC26.3 All day, cancelled and other day events are left out; at most 4 events.
- AC26.4 Ended events are `done: true`.
- AC26.5 Nothing to build from leaves the empty, not logged plan.
- AC26.6 Ticking and unticking a written plan item changes only that line.
- AC26.7 Ticking a built plan item writes the plan down for today and finishes the task.
- AC26.8 An index past the end is 404.

## Open questions
None.
