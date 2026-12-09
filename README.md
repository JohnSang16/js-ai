<div align="center">
  <img src="docs/img/logo.png" width="96" alt="js ai logo">
  <h1>js ai</h1>
  <p><b>open it in the morning. see the one thing to do first today.</b></p>
  <p>js ai reads my calendar, school portal, notes, email and bank accounts, then ranks what matters. nearest real deadline wins. it can only read: it can't send email, edit the calendar or move money.</p>
</div>

<p align="center">
  <img src="docs/img/dashboard.png" width="200" alt="today: the top task with its due time and a suggested work block, focus line, plan and daily reps">
  <img src="docs/img/calendar.png" width="200" alt="calendar: month grid shaded by how busy each day is, with the day's agenda below">
  <img src="docs/img/agent.png" width="200" alt="agent: ask anything about your notes, deadlines and schedule, or switch to homework mode">
  <img src="docs/img/money-overview.png" width="200" alt="money: spending over the last 30 days and where it went by category">
</p>

## what it does

- **today.** pulls every deadline into one ranked list and puts #1 on top with why (due tomorrow, at risk, high effort) and a suggested block from your free time. start the block or snooze it in one tap.
- **calendar.** month grid shaded by how busy each day is, outlines on days with something due, and the day's agenda underneath. tasks you add stay in the agent, never written back to google.
- **agent.** ask anything and get answers from your notes, deadlines and schedule, with sources. homework mode picks a course and answers only from your school notes.
- **money.** spending over time, where it went, budgets, recurring charges and savings goals, from your linked banks.
- **follow through.** a morning check-in (obstacle and an if-then plan), daily reps with streaks, and a 9 pm "did #1 happen?" check.

## how it works

- **backend:** python, fastapi, sqlalchemy and alembic. sources sync on a schedule: google calendar, gmail, the school portal feed, an obsidian vault and plaid.
- **priority engine:** deterministic ranking by deadline, effort and importance. the llm only writes the one paragraph explaining why. it never picks the order.
- **write protection:** every source is read only, enforced by an allowlist and covered by tests. the agent can't send email, edit the calendar or move money.
- **iphone app:** swiftui, talks only to the agent's api. address and token live in the keychain.

## run it

    uv sync
    uv run pytest
    uv run uvicorn app.main:create_app --factory --reload

needs `API_TOKEN` and `DATABASE_URL` in a `.env` file. see `.env.example`. the iphone app is in [`ios/`](ios), see its readme.

## read these

1. `specs/00_principles.md` and `specs/01_overview.md` first
2. `docs/SETUP_CHECKLIST.md` for one time setup
3. `docs/CHECKIN_LOG.md` for progress
