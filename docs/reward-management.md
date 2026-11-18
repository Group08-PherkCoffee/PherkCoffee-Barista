# Reward management (SCRUM-53 / SCRUM-54)

This repository began as the Flutter counter template, without a backend or
authentication implementation. The reward feature therefore includes a small
Dart REST API and SQLite database that can run locally with the Flutter client.
It is intentionally separated into backend, data, domain, and presentation
layers so a shared team backend can replace the local API later without
rewriting the screen.

## Run the local demo

From the repository root, install dependencies once:

```powershell
flutter pub get
```

Start the API in the first terminal. `--seed-demo` explicitly creates two demo
cafés, manager/cashier/customer roles, hashed sessions, and the two prototype
rewards. Without this flag, the server never creates demo users or tokens.

```powershell
dart run bin/server.dart --seed-demo
```

Start the Flutter web app in a second terminal:

```powershell
flutter run -d chrome --dart-define=PHERK_API_BASE_URL=http://127.0.0.1:8080 --dart-define=PHERK_SESSION_TOKEN=demo-manager-session --dart-define=PHERK_CAFE_ID=1
```

The raw demo token is a local fixture only. The database stores its SHA-256
hash. In a shared environment, provide the real authenticated user's session
token and do not use `--seed-demo`.

## Verify

```powershell
flutter analyze
flutter test --reporter expanded
```

The tests cover manager create/edit/pause/resume, validation, unauthenticated
and role failures, cross-café isolation, active customer catalog filtering,
paused and repriced pending redemptions, historical snapshots, file-database
persistence, and Flutter loading/empty/error/success/form states.

## API routes

- `GET /api/v1/cafes/{cafeId}/manage/rewards`
- `POST /api/v1/cafes/{cafeId}/manage/rewards`
- `PATCH /api/v1/cafes/{cafeId}/manage/rewards/{rewardId}`
- `GET /api/v1/cafes/{cafeId}/rewards` (active customer catalog)
- `POST /api/v1/cafes/{cafeId}/redemption-requests`
- `POST /api/v1/cafes/{cafeId}/redemptions`

Every management request resolves the account from the bearer session and then
requires a `staff` row with role `manager` for the URL's café. The client never
sends a manager ID or role. Reward update queries include both reward and café
IDs, so a manager cannot reach another café's record.

Pausing updates `is_active`; it never deletes the reward. A redemption request
saves the reward name and points-cost snapshots. Confirmation rechecks active
status, current cost, single-use state, expiry, and balance inside a database
write transaction. Confirmed redemptions store the snapshots and remain
unchanged by later reward edits.
