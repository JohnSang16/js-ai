# 31: a queue I can reorder by hand

## Why
The ranking pulls from every source at once and can feel random. I want to see the whole list, drag items into my own order, and have the top one become my #1.

## Behavior
1. The sync screen shows the ranked list as a queue. Each row has a small label for its source (reminders, vault, iCollege, calendar, email, manual) and the AI's one line reason when there is one (spec 28).
2. Holding and dragging a row reorders the queue. The app sends `PUT /queue` with the ids from the top down to where the row was dropped, in the new order; rows below it stay automatic. Those tasks lead the ranking in that order (`tasks.manual_rank`); tasks that show up later fall in below them in the automatic order.
3. Whatever is first in the queue is the #1 everywhere: the today screen, the plan and the widget.
4. `DELETE /queue` ("back to auto") clears my order. A task that is done drops out on its own.

## Acceptance criteria
- AC31.1 After `PUT /queue`, `/today` ranks those ids first in that order, and `top_task` is the first.
- AC31.2 Tasks not in the queue keep their automatic order below it.
- AC31.3 `DELETE /queue` restores the automatic order.
- AC31.4 Unknown ids are ignored. Needs the token.

## Open questions
None.

## Added 2026-12-15
5. Apple Reminders never lead on their own: they rank below every other source's tasks, so the #1 comes from vault, iCollege, calendar or email. A reminder I place in the queue by hand still leads.
- AC31.5 An unplaced reminder ranks after every non reminder task, even when due sooner; placed by hand, it is first.
- AC31.6 With only unplaced reminders open there is no #1 (`top_task` is null) and they stay out of the built plan; they still show in the queue.
6. The queue lives in the agent tab (next to chats) with two filters: "#1 queue" (every non reminder task, plus reminders I placed) and "reminders" (reminders only). Only the #1 queue can be dragged. A long press on a reminder offers "make it #1", which puts it first and keeps my order below it.
