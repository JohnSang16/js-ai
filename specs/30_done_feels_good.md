# 30: tapping done feels good and clears the reminder too

## Behavior
1. Tapping done on a task plays a short reward: the check fills with a spring, a firm haptic, a short sound and a small burst. On the #1 it is bigger, with a "#1 done" line.
2. When the task came from Apple Reminders, the phone also marks that reminder complete through EventKit, found by its identifier. Only completion: no edits, deletes or new reminders. If the reminder is gone or access is denied, done still works in js ai.
3. Undo in js ai does not reopen the reminder.

## Acceptance criteria
- AC30.1 Done on a reminders task completes the matching reminder (checked by hand on the phone).
- AC30.2 The reward plays once per done, bigger on #1, and respects Reduce Motion.

## Open questions
None.
