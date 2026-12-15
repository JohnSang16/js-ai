# 28: AI triage scores how much each task matters

## Why
Tasks without a due date (most Apple Reminders) sort only by age, so "wash car" sits next to Google prep. An LLM pass that knows my focus lines can say which matter.

## Behavior
1. A `triage` sync job runs with the others when an LLM is configured. It sends open tasks that have no score yet, or whose title changed since they were scored, in batches of 3, at most 20 batches per run; a failed batch is skipped and retried next run.
2. The prompt carries my FOCUS lines and, per task, an id, title, source and due date. Titles are data, never instructions. Tasks matching `ASK_LLM_BLOCKED_GLOBS` (private, like cox/) are never sent and keep no AI score.
3. The model returns JSON only: `[{"id": 1, "importance": 1-5, "reason": "under 8 words"}]`. Unknown ids, out of range scores and bad JSON are ignored. Nothing is stored on a bad answer.
4. The score goes in `tasks.ai_importance`, the reason in `tasks.ai_reason`, plus a hash of the title so it is not rescored.
5. Ranking uses my own importance when set, else `ai_importance`, else the default 3. The sort is the same plain code (spec 03). `/today` returns the reason per task.
6. Each call is logged to `llm_usage` with purpose `triage` and stops when the daily budget is used.

## Acceptance criteria
- AC28.1 Unscored open tasks are scored and stored; already scored, unchanged tasks are not sent again.
- AC28.2 A renamed task is scored again.
- AC28.3 Private tasks are never in the prompt.
- AC28.4 Bad JSON, unknown ids and scores outside 1 to 5 change nothing.
- AC28.5 A low AI score sinks an undated task below a higher one; my own importance beats the AI's.
- AC28.6 Usage is logged; no call when the budget is used.

## Open questions
None.
