# Sprint 2 implementation and review guide

## Architecture

The Flutter client uses `ApiClient` for JSON calls to the Shelf API. The API
resolves the bearer session, checks the selected cafe on every protected route,
and performs points writes inside SQLite transactions. Versioned migrations
define memberships, earning rules, purchases, rewards, redemption requests,
redemptions, and the signed points ledger. SQLite is retained because it was
the backend already introduced in this repository; the service boundaries and
transaction rules are suitable for a later MySQL adapter.

Customer screens use a mobile bottom navigation. Cashier and manager screens
use the prototype's brown desktop sidebar and collapse cleanly on narrow
screens. QR images are standards-compliant codes produced by `qr_flutter`.
Cashiers can scan them with `mobile_scanner` or use manual entry after denying
camera permission.

## Local setup

```powershell
flutter pub get
dart run bin/server.dart --seed-demo
```

In another terminal:

```powershell
flutter run -d chrome --dart-define=PHERK_API_BASE_URL=http://127.0.0.1:8080
```

Review accounts all use `Coffee123!`:

- `customer@demo.test`
- `cashier@demo.test`
- `owner@demo.test`
- `other-owner@demo.test`
- `newcustomer@demo.test`

The first three are offered as one-tap choices on the sign-in screen. Use the
avatar menu to switch a manager between customer, cashier, and manager views.

## Safe disposable reset

Stop the API, then run:

```powershell
dart run bin/reset_demo.dart --confirm
dart run bin/server.dart --seed-demo
```

The reset command refuses to remove a database outside this project's
`.dart_tool` directory. It never targets an arbitrary or shared database.

## Demonstration

1. Sign in as the customer. Bloom & Bean starts at 0 points and Riverstone at 10.
2. Open Bloom & Bean and display member QR `M1028`.
3. Sign in as cashier (or switch the manager to cashier view), scan the code,
   and record `$24.75` with a new receipt. The server awards 24 points.
4. Submit the identical receipt again; the original result is returned and no
   extra points are issued.
5. Return to the customer, request the 20-point iced-latte reward, and observe
   that the balance remains 24 while the code is only pending.
6. Preview and confirm the reward as cashier. Bloom & Bean becomes 4 and
   Riverstone remains 10. Reusing the same code returns the committed result
   without another deduction.
7. Open manager overview to see the purchase, lifetime points issued, and
   redemption counts. Open Rewards to edit, pause, and resume the catalog.

## Verification

```powershell
flutter analyze
flutter test --reporter expanded
flutter build web
```

`docs/reconciliation.sql` contains read-only balance and duplicate-source
checks for the disposable database.
