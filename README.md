# PherkCoffee Barista

A Flutter app for Android and iOS café staff. The phone layout switches between **Award points** and **Redeem reward**. On a tablet, the same tools sit beside the café selector.

## Run on Android or iOS

1. Start MySQL and run `dart run bin/server.dart` from the sibling `pherkcoffee_customer` repository. This is the authoritative API used by all three apps. The SQLite server in this repository is a legacy test/demo fixture. The barista client needs only the shared API URL.
2. From this directory, run `flutter pub get` and then `flutter run` with an Android emulator or iOS Simulator selected.
3. Sign in with a staff or manager account assigned to a café. Use the café selector if your account has multiple assignments.

For local development, Android emulator uses `http://10.0.2.2:8080` and iOS Simulator uses `http://127.0.0.1:8080`. For a physical test device on the same network, run the shared API with `PHERK_API_HOST=0.0.0.0` and pass the computer's LAN URL with `--dart-define=PHERK_API_BASE_URL=http://<lan-address>:8080` in a debug build. A release build should use an HTTPS API.

The [shared review guide](../pherkcoffee_customer/docs/sprint2-implementation.md) explains how to use a disposable MySQL demo schema. In that schema, the cashier account is `cashier@demo.test` with the documented demo password. The original workflow specification lives in the [customer repository](../pherkcoffee_customer/docs/sprint2-specification.md).

## Create a staff login

From `pherkcoffee_customer`, run:

```sh
dart run bin/create_staff.dart
```

Choose a café and enter the staff email. For a new account, enter a display name and confirm the password at the hidden prompts. An existing account keeps its password. Sign in to the barista app with that email and password.

The shared server verifies the password hash stored in `accounts.password_hash`. The `staff` table stores the account's café and role.

## Use at the counter

- **Award points** lets staff scan the customer's membership QR or enter the member ID. After lookup, enter the USD receipt amount and reference. The API calculates the points. Reusing the same receipt details shows the saved award.
- **Redeem reward** lets staff scan or paste a reward code and review its cost and the customer's remaining balance. Confirmation records the deduction. Manual entry is available whenever the camera cannot be used.
- Changing café clears the current counter form. Purchase and redemption data are scoped by the shared API to the selected café.

## Checks

```sh
flutter analyze
flutter test
flutter build apk --debug
flutter build ios --simulator
```
