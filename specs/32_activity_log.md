# 32. Activity log pushed to the vault

## Why
I want a dated record of what I actually did in the app, kept in my vault next to my other logs.

## What gets logged
The backend stores each action as it happens: time (UTC), kind, one line of text.
- plan circle ticked or unticked, with the item text (and the task's source when it has one)
- task done, with its source, whether it was my #1, and whether the phone also completed the Apple Reminder
- morning check in saved
- focus set
- vision board photo added or removed
- log today saved, or closed with the x

Not logged: queue reordering (reorder, make it #1, back to auto), and never chat text (rule 15).

## The file
One file, `daily-agent-logs/activity.md` in the vault. It is only ever appended to. A bookmark line marks how far it has been pushed:

`<!-- js ai bookmark: pushed through 2026-12-15T23:55:00Z (nightly) -->`

A push removes the old bookmark, appends every action newer than it under `## yyyy-mm-dd` headers (local time), then writes the bookmark again at the end with the new time.

## When it pushes
- nightly at 23:55 local time
- whenever I tap "push log now" in the app (`POST /activity/push`)
- catch up: if the last bookmark is from before yesterday (the Mac was asleep or off), it pushes at the next minute check

## Missed nights
The bookmark's timestamp tells it the last push. Each local day strictly between the last push's day and today with no push gets a line `- missed push on yyyy-mm-dd` in the next push.

## Git
Push commits only that file in the vault (`docs(personal): log js ai activity for <date>`) and pushes. If the push is rejected, it pulls with rebase and autostash, then pushes once more. A failed push leaves the commit local; the next push carries it.

## Acceptance criteria
- AC32.1 Ticking a plan circle, marking a task done (with `top` and `reminder` flags), saving check in, setting focus, adding or removing a vision photo, and saving log today each record one action. Reordering the queue records nothing.
- AC32.2 `POST /activity` records a phone-only action (`log today closed`, reminder completed); unknown kinds are 422.
- AC32.3 A push appends actions newer than the bookmark under date headers and moves the bookmark to the end; earlier text is kept unchanged.
- AC32.4 A second push with no new actions appends nothing but a new bookmark.
- AC32.5 Days between the last push and today with no push are listed as missed.
- AC32.6 `POST /activity/push` commits only the activity file in the vault repo and pushes it to the remote.
- AC32.7 The nightly check pushes at or after 23:55 local when today has no push yet, and catches up when the last push is before yesterday; otherwise it does nothing.
- AC32.8 When the vault is mid rebase or merge, or HEAD is detached, a push writes and commits nothing and reports busy; the next check tries again.
