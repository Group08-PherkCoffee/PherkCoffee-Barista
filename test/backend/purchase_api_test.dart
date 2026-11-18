import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pherkcoffee/backend/api.dart';
import 'package:pherkcoffee/backend/database.dart';
import 'package:shelf/shelf.dart';

void main() {
  late LoyaltyDatabase database;
  late Handler handler;

  setUp(() {
    database = LoyaltyDatabase.memory()
      ..migrate()
      ..seedDemo();
    handler = LoyaltyApi(
      database,
      clock: () => DateTime.utc(2026, 11, 18, 10),
    ).handler;
  });

  tearDown(() => database.dispose());

  group('SCRUM-46: Staff records purchase & awards points API contract', () {
    test('valid purchase records successfully and returns calculated award', () async {
      final response = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 2475,
          'receiptReference': 'BB-1048',
        },
      );
      expect(response.statusCode, 201);

      final data = await _data(response);
      final purchase = data['purchase'] as Map<String, dynamic>;
      expect(purchase['awardedPoints'], 24);
      expect(purchase['pointsBalance'], 24);
      expect(purchase['amountCents'], 2475);
      expect(purchase['receiptReference'], 'BB-1048');
      expect(data['replayed'], isFalse);
    });

    test('rejects missing or invalid fields with field-level validation errors', () async {
      final invalidBodies = [
        {'memberId': '', 'amountCents': 100, 'receiptReference': 'R1'},
        {'memberId': 'M1028', 'amountCents': 0, 'receiptReference': 'R2'},
        {'memberId': 'M1028', 'amountCents': -50, 'receiptReference': 'R3'},
        {'memberId': 'M1028', 'amountCents': 100, 'receiptReference': ''},
      ];

      for (final body in invalidBodies) {
        final res = await _send(
          handler,
          'POST',
          '/api/v1/cafes/1/purchases',
          demoCashierToken,
          body,
        );
        expect(res.statusCode, 400);
        final data = await _data(res);
        expect((data['error'] as Map)['code'], 'VALIDATION_ERROR');
      }
    });

    test('staff resolves café member by QR prefix or plain ID before recording', () async {
      final plain = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/members/lookup',
        demoCashierToken,
        {'memberId': 'M1028'},
      );
      expect(plain.statusCode, 200);
      expect((await _data(plain))['member']['memberId'], 'M1028');

      final qr = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/members/lookup',
        demoCashierToken,
        {'memberId': 'PHERK_MEMBER:M1028'},
      );
      expect(qr.statusCode, 200);
      expect((await _data(qr))['member']['name'], 'Demo Customer');
    });
  });

  group('SCRUM-47: Atomic purchase and points recording', () {
    test('purchase, earned ledger delta, and balance commit atomically in one transaction',
        () async {
      final initialBalance = database.db
          .select('SELECT points_balance FROM memberships WHERE id=1')
          .first['points_balance'] as int;
      expect(initialBalance, 0);

      final res = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 1500,
          'receiptReference': 'REC-ATOMIC-01',
        },
      );
      expect(res.statusCode, 201);
      final purchaseId = (await _data(res))['purchase']['id'] as int;

      // 1. purchases table has the record
      final purchaseRow = database.db.select(
        'SELECT * FROM purchases WHERE id=?',
        [purchaseId],
      ).first;
      expect(purchaseRow['amount_cents'], 1500);
      expect(purchaseRow['awarded_points'], 15);

      // 2. points ledger has exactly one earned entry
      final ledgerRows = database.db.select(
        'SELECT * FROM points WHERE purchase_id=?',
        [purchaseId],
      );
      expect(ledgerRows.length, 1);
      expect(ledgerRows.first['type'], 'earned');
      expect(ledgerRows.first['delta'], 15);
      expect(ledgerRows.first['membership_id'], 1);

      // 3. memberships points_balance is updated
      final newBalance = database.db
          .select('SELECT points_balance FROM memberships WHERE id=1')
          .first['points_balance'] as int;
      expect(newBalance, 15);

      // 4. Reconciliation check: balance equals sum of ledger deltas
      _verifyReconciliation(database);
    });

    test('zero-point purchase saves purchase row but disallows zero ledger delta',
        () async {
      final initialPointsCount = database.db
          .select('SELECT COUNT(*) AS val FROM points')
          .first['val'] as int;

      // $0.40 with floor rounding earns 0 points
      final res = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 40,
          'receiptReference': 'REC-ZERO-01',
        },
      );
      expect(res.statusCode, 201);
      final data = await _data(res);
      expect(data['purchase']['awardedPoints'], 0);
      expect(data['purchase']['pointsBalance'], 0);

      // Purchase record exists
      final purchaseRow = database.db.select(
        "SELECT * FROM purchases WHERE receipt_reference='REC-ZERO-01'",
      );
      expect(purchaseRow.length, 1);
      expect(purchaseRow.first['awarded_points'], 0);

      // No new ledger entry was written (delta <> 0 constraint satisfied)
      final finalPointsCount = database.db
          .select('SELECT COUNT(*) AS val FROM points')
          .first['val'] as int;
      expect(finalPointsCount, initialPointsCount);

      // Balance remains 0
      final balance = database.db
          .select('SELECT points_balance FROM memberships WHERE id=1')
          .first['points_balance'] as int;
      expect(balance, 0);

      _verifyReconciliation(database);
    });

    test('reconciliation verification passes across all members and cafes', () {
      _verifyReconciliation(database);
    });
  });

  group('SCRUM-48: Duplicate purchase prevention', () {
    test('identical duplicate submission replays without awarding points twice',
        () async {
      final first = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 2475,
          'receiptReference': ' bb-1048 ',
        },
      );
      expect(first.statusCode, 201);
      expect((await _data(first))['replayed'], isFalse);

      final retry = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 2475,
          'receiptReference': 'BB-1048',
        },
      );
      expect(retry.statusCode, 200);
      expect((await _data(retry))['replayed'], isTrue);

      // Exactly 1 purchase record and 1 points ledger record
      expect(
        database.db
            .select("SELECT COUNT(*) AS val FROM purchases WHERE cafe_id=1 AND receipt_normalized='BB-1048'")
            .first['val'],
        1,
      );
      expect(
        database.db
            .select('SELECT points_balance FROM memberships WHERE id=1')
            .first['points_balance'],
        24,
      );

      _verifyReconciliation(database);
    });

    test('altered amount on duplicate receipt causes 409 RECEIPT_CONFLICT',
        () async {
      await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 1000,
          'receiptReference': 'CONFLICT-REC',
        },
      );

      final conflict = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 2000,
          'receiptReference': 'conflict-rec',
        },
      );
      expect(conflict.statusCode, 409);
      final error = (await _data(conflict))['error'] as Map<String, dynamic>;
      expect(error['code'], 'RECEIPT_CONFLICT');
    });

    test('same receipt reference can be used in different cafes without conflict',
        () async {
      // Café 1 purchase with receipt "SHARED-RECEIPT-01"
      final cafe1Res = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 1000,
          'receiptReference': 'SHARED-RECEIPT-01',
        },
      );
      expect(cafe1Res.statusCode, 201);

      // Café 2 purchase with same receipt "SHARED-RECEIPT-01" by Café 2 manager
      final cafe2Res = await _send(
        handler,
        'POST',
        '/api/v1/cafes/2/purchases',
        demoOtherManagerToken,
        {
          'memberId': 'M2042',
          'amountCents': 1500,
          'receiptReference': 'SHARED-RECEIPT-01',
        },
      );
      expect(cafe2Res.statusCode, 201);

      _verifyReconciliation(database);
    });
  });

  group('SCRUM-49: Calculated balances, earning rules & café isolation', () {
    test('FLOOR vs HALF_UP rounding rules calculate accurately', () async {
      // Café 1 default rule: 1 pt/$ with FLOOR
      final floorRes = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 475,
          'receiptReference': 'FLOOR-475',
        },
      );
      expect(floorRes.statusCode, 201);
      expect((await _data(floorRes))['purchase']['awardedPoints'], 4);

      // Update Café 1 rule to HALF_UP
      await _send(
        handler,
        'PUT',
        '/api/v1/cafes/1/earning-rule',
        demoManagerToken,
        {'pointsPerDollar': 1, 'roundingMode': 'HALF_UP'},
      );

      // $4.75 with HALF_UP awards 5 points
      final halfUp475 = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 475,
          'receiptReference': 'HALFUP-475',
        },
      );
      expect(halfUp475.statusCode, 201);
      expect((await _data(halfUp475))['purchase']['awardedPoints'], 5);

      // $4.49 with HALF_UP awards 4 points
      final halfUp449 = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 449,
          'receiptReference': 'HALFUP-449',
        },
      );
      expect(halfUp449.statusCode, 201);
      expect((await _data(halfUp449))['purchase']['awardedPoints'], 4);

      // $4.50 with HALF_UP awards 5 points
      final halfUp450 = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 450,
          'receiptReference': 'HALFUP-450',
        },
      );
      expect(halfUp450.statusCode, 201);
      expect((await _data(halfUp450))['purchase']['awardedPoints'], 5);
    });

    test('custom points rate (2 points per dollar) awards double points',
        () async {
      await _send(
        handler,
        'PUT',
        '/api/v1/cafes/1/earning-rule',
        demoManagerToken,
        {'pointsPerDollar': 2, 'roundingMode': 'FLOOR'},
      );

      final doubleRes = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 500,
          'receiptReference': 'DOUBLE-RATE',
        },
      );
      expect(doubleRes.statusCode, 201);
      expect((await _data(doubleRes))['purchase']['awardedPoints'], 10);
    });

    test('role isolation: only authorized staff/manager for target cafe can record',
        () async {
      // 1. Customer cannot record purchases (403)
      final customerRes = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCustomerToken,
        {'memberId': 'M1028', 'amountCents': 1000, 'receiptReference': 'CUST-TRY'},
      );
      expect(customerRes.statusCode, 403);

      // 2. Staff from Café 1 cannot record purchases at Café 2 (403)
      final wrongStaffRes = await _send(
        handler,
        'POST',
        '/api/v1/cafes/2/purchases',
        demoCashierToken,
        {'memberId': 'M2042', 'amountCents': 1000, 'receiptReference': 'WRONG-CAFE'},
      );
      expect(wrongStaffRes.statusCode, 403);

      // 3. Unauthenticated request is rejected (401)
      final noAuthRes = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/v1/cafes/1/purchases'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'memberId': 'M1028',
            'amountCents': 1000,
            'receiptReference': 'NO-AUTH',
          }),
        ),
      );
      expect(noAuthRes.statusCode, 401);
    });

    test('café member isolation: cannot award points to a member of a different café',
        () async {
      // M2042 belongs to Café 2, cannot be recorded by Café 1 cashier
      final res = await _send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M2042',
          'amountCents': 1000,
          'receiptReference': 'CROSS-MEMBER',
        },
      );
      expect(res.statusCode, 404);
      final error = (await _data(res))['error'] as Map<String, dynamic>;
      expect(error['code'], 'MEMBER_NOT_FOUND');
    });
  });
}

void _verifyReconciliation(LoyaltyDatabase database) {
  // Check 1: points_balance must equal sum of deltas
  final balanceMismatches = database.db.select('''
    SELECT m.cafe_id, m.id AS membership_id, m.points_balance,
           COALESCE(SUM(p.delta), 0) AS ledger_balance
    FROM memberships m
    LEFT JOIN points p ON p.cafe_id = m.cafe_id AND p.membership_id = m.id
    GROUP BY m.cafe_id, m.id, m.points_balance
    HAVING m.points_balance <> COALESCE(SUM(p.delta), 0)
  ''');
  expect(balanceMismatches, isEmpty, reason: 'Balance mismatch detected');

  // Check 2: No duplicate ledger entries per purchase
  final duplicatePurchases = database.db.select('''
    SELECT purchase_id, COUNT(*) AS entries
    FROM points WHERE purchase_id IS NOT NULL GROUP BY purchase_id HAVING COUNT(*) > 1
  ''');
  expect(duplicatePurchases, isEmpty, reason: 'Duplicate purchase ledger entries');
}

Future<Response> _send(
  Handler handler,
  String method,
  String path,
  String token, [
  Map<String, Object?>? body,
]) async =>
    await handler(
      Request(
        method,
        Uri.parse('http://localhost$path'),
        headers: {
          'authorization': 'Bearer $token',
          if (body != null) 'content-type': 'application/json',
        },
        body: body == null ? null : jsonEncode(body),
      ),
    );

Future<Map<String, dynamic>> _data(Response response) async =>
    jsonDecode(await response.readAsString()) as Map<String, dynamic>;
