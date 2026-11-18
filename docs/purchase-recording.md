# Staff records a purchase and awards points (SCRUM-17)

## Overview

Story **SCRUM-17** (`Staff records a purchase and awards points`) enables cashiers to record member purchases at the counter and award loyalty points according to the café's configured earning rule.

This document outlines the architecture, implementation, and verification across the four subtasks:
- **SCRUM-46**: Build purchase entry form
- **SCRUM-47**: Implement atomic purchase and points recording
- **SCRUM-48**: Prevent duplicate purchase submission
- **SCRUM-49**: Test calculated balances, earning rates, and café isolation

---

## 1. Architecture

Following the domain-driven layered architecture used in reward management:

```
lib/purchases/
├── domain/
│   └── purchase.dart                   # MemberLookupResult, PurchaseRecord models
├── data/
│   └── purchase_repository.dart        # PurchaseRepository interface, HttpPurchaseRepository, FakePurchaseRepository
└── presentation/
    ├── purchase_controller.dart        # PurchaseController (ChangeNotifier state & validation)
    └── purchase_entry_form.dart        # PurchaseEntryForm UI component (counter form & success card)
```

The presentation layer is integrated directly into the `CashierWorkspace` in `lib/app/full_app.dart`.

---

## 2. Subtask Implementations

### SCRUM-46 · Build purchase entry form
- **Member Selection**: Cashiers can lookup members via scanned QR payload (`PHERK_MEMBER:M1028`) or manual member ID (`M1028`). Displays member name, public ID, and current points balance.
- **Purchase Details**: Inputs for purchase amount in dollars (e.g., `$24.75`) and unique café receipt reference (e.g., `BB-1048`).
- **Validation**: Enforces positive purchase amounts and non-empty receipt reference with field-level error messages.
- **Server-Calculated Award**: Displays the server-derived points award prominently upon completion (e.g., `24 points added` or `0 points earned`).
- **Completion Screen**: Implements the layout specified in `prototype_images/09_Cashier_-_Points_Added.png` with details summary (Member, Receipt reference, Amount, Points earned, and Updated balance) and a "Record another purchase" action.

### SCRUM-47 · Implement atomic purchase and points recording
- **Atomic Transaction**: Purchase insert, points ledger delta, and membership balance update are executed inside a single SQLite `BEGIN IMMEDIATE ... COMMIT` block.
- **Zero-Point Purchases**: Purchases rounding to 0 points (e.g., `$0.40` with 1 pt/$ under `FLOOR`) record the purchase row with `awarded_points = 0`, but disallow zero-delta entries in the signed points ledger and leave the points balance untouched.
- **Rollback Safety**: Any unexpected failure automatically triggers `ROLLBACK`, leaving zero partial financial writes.
- **Reconciliation Check**: Invariant verified via `docs/reconciliation.sql` where `memberships.points_balance == SUM(points.delta)`.

### SCRUM-48 · Prevent duplicate purchase submission
- **Receipt Uniqueness**: Enforced via `UNIQUE(cafe_id, receipt_normalized)` on the `purchases` table.
- **Normalization**: Receipt references are stripped of surrounding whitespace and converted to uppercase (e.g., `' bb-1048 '` normalizes to `'BB-1048'`).
- **Idempotent Replay**: An identical retry (same café, member, and amount) returns HTTP `200 OK` with `replayed: true` and the original purchase record without awarding points twice.
- **Altered Data Conflict**: Re-submitting an existing receipt reference with a different amount or different member returns HTTP `409 Conflict` with code `RECEIPT_CONFLICT`.
- **Café Scoping**: The same receipt reference can be used at another café without conflict.

### SCRUM-49 · Test calculated balances, rules & café isolation
- **Earning Rules**:
  - `FLOOR`: `(cents * rate) ~/ 100` (e.g., `$4.75` at 1 pt/$ yields 4 points).
  - `HALF_UP`: `(cents * rate + 50) ~/ 100` (e.g., `$4.75` at 1 pt/$ yields 5 points; `$4.49` yields 4 points; `$4.50` yields 5 points).
  - Custom rates (e.g., 2 pt/$ awards double points).
  - Rule updates apply strictly to subsequent purchases.
- **Role Isolation**: Only accounts with `staff` or `manager` roles assigned to the target café can record purchases (returns HTTP `403 Forbidden` for customers or staff from another café).
- **Member Isolation**: Staff cannot award points to a member belonging to another café (returns HTTP `404 MEMBER_NOT_FOUND`).

---

## 3. Verification

Run the full suite of automated tests:

```powershell
flutter analyze
flutter test --reporter expanded
```

The test suites covering this story include:
- `test/purchases/purchase_entry_form_test.dart`: 8 widget tests verifying member lookup, validation, calculated award display, zero points, replay banner, conflict error, and form reset.
- `test/backend/purchase_api_test.dart`: 11 backend integration tests verifying API contracts, atomic transactions, zero-point purchases, duplicate receipt replays, conflicts, cross-café independence, FLOOR vs HALF_UP math, role isolation, and reconciliation queries.
- `test/backend/sprint2_api_test.dart`: End-to-end multi-role sprint verification.
