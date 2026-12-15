# 29: ask chats live on the backend

## Why
Ask chats were kept only on the phone (rule 15 said the backend keeps no questions). Deleting the app lost them. Rule 15 now allows storing them in this backend's own database, never in logs, git or any other service.

## Behavior
1. `chats` table: a client chosen UUID `id`, `updated_at`, and `body`, the chat's JSON (turns with question and reply) exactly as the app keeps it.
2. `GET /chats` returns every chat, newest first. `PUT /chats/{id}` creates or replaces one. `DELETE /chats/{id}` removes it.
3. Chat text is never logged. Request logs keep only method, path and status.
4. The app keeps its local file as a cache and sends each chat to the backend when it changes. On open it merges the two lists, newer copy wins, and re-sends any chat only the phone has (so the first launch uploads every existing chat, and nothing is dropped if an upload failed).

## Acceptance criteria
- AC29.1 A chat put is returned by the list, newest first, byte for byte the same body.
- AC29.2 Putting the same id replaces it; delete removes it.
- AC29.3 Bodies over 1 MB are refused.
- AC29.4 Nothing from a chat body appears in the logs.
- AC29.5 All of these need the token.

## Open questions
None.
