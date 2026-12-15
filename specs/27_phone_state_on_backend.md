# 27: the check in streak and vision board live on the backend

## Why
The check in streak and the vision board were kept only on the phone (spec 20, spec 21). Deleting the app erased them. The backend already keeps everything else, so these move there and the phone only shows them.

## Behavior

### Streak
1. Finishing or skipping the morning check in calls `PUT /checkin/today` with `{"checked_in": true}`. The day row records it.
2. `GET /checkin/today` adds `checked_in` (today) and `streak`: days in a row with a check in, counted back from today, or from yesterday when today has none yet. A missed day resets it. This replaces the phone's count (AC21.3 keeps the same meaning).
3. `POST /checkin/backfill` with `{"days": ["YYYY-MM-DD", ...]}` marks those days checked in, so the phone can hand over the streak it already had. Days in the future are refused. It is safe to send twice.

### Vision board
4. Photos are stored as files under the backend's data folder (`VISION_DIR`, default `data/vision/`), never in git. Rows in `vision_photos` keep the file name, caption and order.
5. `GET /vision` lists photos in order with id and caption. `GET /vision/{id}` returns the image. `POST /vision` uploads one JPEG as the raw request body (max 2 MB), with an optional `caption` query value. `PATCH /vision/{id}` sets the caption. `DELETE /vision/{id}` removes the row and the file.
6. On first launch after this change, the app uploads the photos it has on the phone once, then reads the board from the backend.

## Acceptance criteria
- AC27.1 `checked_in: true` is saved for today and shows in `GET /checkin/today`.
- AC27.2 The streak counts back from today, or from yesterday when today is not done, and stops at a gap.
- AC27.3 Backfill marks the given days, ignores repeats, refuses future days.
- AC27.4 A photo uploaded with a caption is listed, served back byte for byte, recaptioned and deleted (file gone too).
- AC27.5 Uploads that are not JPEG or are over 2 MB are refused.
- AC27.6 All of these need the token.

## Open questions
1. Ask chats stay on the phone. Rule 15 says the backend keeps no questions. Moving them needs John to change that rule first.
