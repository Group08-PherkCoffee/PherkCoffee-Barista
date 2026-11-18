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
      clock: () => DateTime.utc(2026, 11, 18, 8),
    ).handler;
  });
  tearDown(() => database.dispose());

  test(
    'demo purchase is floored, replayed once, and cafe balances stay isolated',
    () async {
      final purchase = await send(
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
      expect(purchase.statusCode, 201);
      expect((await data(purchase))['purchase']['awardedPoints'], 24);

      final retry = await send(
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
      expect((await data(retry))['replayed'], isTrue);
      expect(
        database.db
            .select('SELECT COUNT(*) value FROM purchases WHERE cafe_id=1')
            .first['value'],
        1,
      );
      expect(
        database.db
            .select('SELECT points_balance FROM memberships WHERE id=1')
            .first['points_balance'],
        24,
      );
      expect(
        database.db
            .select('SELECT points_balance FROM memberships WHERE id=2')
            .first['points_balance'],
        10,
      );
    },
  );

  test(
    'reward request and preview do not spend; confirmation spends once',
    () async {
      await send(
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
      final issued = await send(
        handler,
        'POST',
        '/api/v1/cafes/1/redemption-requests',
        demoCustomerToken,
        {'rewardId': 1},
      );
      final token = (await data(issued))['qrPayload'] as String;
      expect(
        database.db
            .select('SELECT points_balance FROM memberships WHERE id=1')
            .first['points_balance'],
        24,
      );
      final preview = await send(
        handler,
        'POST',
        '/api/v1/cafes/1/redemption-preview',
        demoCashierToken,
        {'token': token},
      );
      expect(preview.statusCode, 200);
      expect(
        database.db
            .select('SELECT points_balance FROM memberships WHERE id=1')
            .first['points_balance'],
        24,
      );
      final confirmed = await send(
        handler,
        'POST',
        '/api/v1/cafes/1/redemptions',
        demoCashierToken,
        {'token': token},
      );
      expect(confirmed.statusCode, 201);
      final replay = await send(
        handler,
        'POST',
        '/api/v1/cafes/1/redemptions',
        demoCashierToken,
        {'token': token},
      );
      expect(replay.statusCode, 200);
      expect((await data(replay))['replayed'], isTrue);
      expect(
        database.db
            .select('SELECT points_balance FROM memberships WHERE id=1')
            .first['points_balance'],
        4,
      );
      expect(
        database.db
            .select('SELECT points_balance FROM memberships WHERE id=2')
            .first['points_balance'],
        10,
      );
      expect(
        database.db
            .select('SELECT COUNT(*) value FROM redemptions')
            .first['value'],
        1,
      );
    },
  );

  test(
    'dashboard uses independent aggregates and includes lifetime issued points',
    () async {
      await send(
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
      final dashboard = await send(
        handler,
        'GET',
        '/api/v1/cafes/1/dashboard',
        demoManagerToken,
      );
      final metrics =
          (await data(dashboard))['metrics'] as Map<String, dynamic>;
      expect(metrics, containsPair('totalMembers', 1));
      expect(metrics, containsPair('recordedPurchases', 1));
      expect(metrics, containsPair('totalPointsIssued', 24));
      expect(metrics, containsPair('confirmedRedemptions', 0));
    },
  );

  test('wrong roles and wrong cafe member lookup are denied', () async {
    expect(
      (await send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCustomerToken,
        {'memberId': 'M1028', 'amountCents': 100, 'receiptReference': 'X'},
      )).statusCode,
      403,
    );
    final wrongCafe = await send(
      handler,
      'POST',
      '/api/v1/cafes/2/members/lookup',
      demoOtherManagerToken,
      {'memberId': 'M1028'},
    );
    expect(wrongCafe.statusCode, 404);
  });

  test(
    'registration, login, current user, and logout form a real session',
    () async {
      final created = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/v1/accounts'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'name': 'New Reviewer',
            'email': 'reviewer@example.test',
            'password': 'Coffee123!',
          }),
        ),
      );
      expect(created.statusCode, 201);
      final duplicate = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/v1/accounts'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'name': 'Duplicate',
            'email': 'REVIEWER@example.test',
            'password': 'Coffee123!',
          }),
        ),
      );
      expect(duplicate.statusCode, 409);
      final login = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/v1/sessions'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'email': 'reviewer@example.test',
            'password': 'Coffee123!',
          }),
        ),
      );
      final token = (await data(login))['token'] as String;
      expect((await send(handler, 'GET', '/api/v1/me', token)).statusCode, 200);
      expect(
        (await send(
          handler,
          'DELETE',
          '/api/v1/sessions/current',
          token,
        )).statusCode,
        204,
      );
      expect((await send(handler, 'GET', '/api/v1/me', token)).statusCode, 401);
    },
  );

  test(
    'join is idempotent and HALF_UP applies only to future purchases',
    () async {
      final first = await send(
        handler,
        'POST',
        '/api/v1/cafes/3/membership',
        demoCustomerToken,
      );
      expect(first.statusCode, 201);
      final memberId = (await data(first))['membership']['memberId'];
      final second = await send(
        handler,
        'POST',
        '/api/v1/cafes/3/membership',
        demoCustomerToken,
      );
      expect(second.statusCode, 200);
      expect((await data(second))['membership']['memberId'], memberId);

      await send(
        handler,
        'PUT',
        '/api/v1/cafes/1/earning-rule',
        demoManagerToken,
        {'pointsPerDollar': 1, 'roundingMode': 'HALF_UP'},
      );
      final purchase = await send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 475,
          'receiptReference': 'ROUND-1',
        },
      );
      expect((await data(purchase))['purchase']['awardedPoints'], 5);
    },
  );

  test(
    'receipt conflict and wrong QR type return stable business errors',
    () async {
      await send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 100,
          'receiptReference': 'CONFLICT',
        },
      );
      final conflict = await send(
        handler,
        'POST',
        '/api/v1/cafes/1/purchases',
        demoCashierToken,
        {
          'memberId': 'M1028',
          'amountCents': 200,
          'receiptReference': ' conflict ',
        },
      );
      expect(conflict.statusCode, 409);
      expect(
        ((await data(conflict))['error'] as Map)['code'],
        'RECEIPT_CONFLICT',
      );
      final wrong = await send(
        handler,
        'POST',
        '/api/v1/cafes/1/members/lookup',
        demoCashierToken,
        {'qrPayload': 'PHERK_REWARD:not-a-member'},
      );
      expect(wrong.statusCode, 400);
      expect(((await data(wrong))['error'] as Map)['code'], 'WRONG_QR_TYPE');
    },
  );

  test(
    'demo seed is repeatable and preserves balances and transaction totals',
    () {
      database.seedDemo();
      database.seedDemo();
      expect(
        database.db.select('SELECT COUNT(*) value FROM cafes').first['value'],
        3,
      );
      expect(
        database.db
            .select('SELECT points_balance FROM memberships WHERE id=1')
            .first['points_balance'],
        0,
      );
      expect(
        database.db
            .select('SELECT points_balance FROM memberships WHERE id=2')
            .first['points_balance'],
        10,
      );
      expect(
        database.db
            .select('SELECT COUNT(*) value FROM purchases WHERE id=900')
            .first['value'],
        1,
      );
      expect(
        database.db
            .select('SELECT COUNT(*) value FROM points WHERE purchase_id=900')
            .first['value'],
        1,
      );
    },
  );
}

Future<Response> send(
  Handler handler,
  String method,
  String path,
  String token, [
  Map<String, Object?>? body,
]) async => await handler(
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
Future<Map<String, dynamic>> data(Response response) async =>
    jsonDecode(await response.readAsString()) as Map<String, dynamic>;
