import 'dart:convert';
import 'dart:io';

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
    // Reward-management tests exercise lifecycle guards independently of the
    // end-to-end fixture's intentional zero starting balance.
    database.db.execute(
      'UPDATE memberships SET points_balance = 100 WHERE id = 1',
    );
    handler = LoyaltyApi(
      database,
      clock: () => DateTime.utc(2026, 11, 18, 5),
    ).handler;
  });

  tearDown(() => database.dispose());

  group('manager reward management', () {
    test('manager creates, edits, pauses, resumes, and lists rewards', () async {
      final created = await send(
        handler,
        'POST',
        '/api/v1/cafes/1/manage/rewards',
        token: demoManagerToken,
        body: {'name': 'Cookie', 'description': 'One cookie', 'pointsCost': 25},
      );
      expect(created.statusCode, 201);
      final reward = (await json(created))['reward'] as Map<String, dynamic>;
      final id = reward['id'] as int;
      expect(reward, containsPair('pointsCost', 25));

      final edited = await send(
        handler,
        'PATCH',
        '/api/v1/cafes/1/manage/rewards/$id',
        token: demoManagerToken,
        body: {'name': 'Large cookie', 'pointsCost': 40},
      );
      expect(edited.statusCode, 200);
      expect((await json(edited))['reward'], containsPair('name', 'Large cookie'));

      final paused = await patchStatus(handler, id, false);
      expect((await json(paused))['reward'], containsPair('isActive', false));

      final managed = await send(
        handler,
        'GET',
        '/api/v1/cafes/1/manage/rewards',
        token: demoManagerToken,
      );
      final managedRewards = (await json(managed))['rewards'] as List<dynamic>;
      expect(managedRewards.any((item) => item['id'] == id && item['isActive'] == false), isTrue);

      final public = await send(handler, 'GET', '/api/v1/cafes/1/rewards');
      final publicRewards = (await json(public))['rewards'] as List<dynamic>;
      expect(publicRewards.any((item) => item['id'] == id), isFalse);

      final resumed = await patchStatus(handler, id, true);
      expect((await json(resumed))['reward'], containsPair('isActive', true));
    });

    test('rejects empty names and non-positive, decimal, or invalid costs', () async {
      final invalidBodies = <Map<String, Object?>>[
        {'name': '', 'pointsCost': 10},
        {'name': 'No cost', 'pointsCost': 0},
        {'name': 'Negative', 'pointsCost': -1},
        {'name': 'Decimal', 'pointsCost': 1.5},
        {'name': 'Text', 'pointsCost': 'ten'},
      ];
      for (final body in invalidBodies) {
        final response = await send(
          handler,
          'POST',
          '/api/v1/cafes/1/manage/rewards',
          token: demoManagerToken,
          body: body,
        );
        expect(response.statusCode, 400, reason: '$body');
        final error = (await json(response))['error'] as Map<String, dynamic>;
        expect(error['code'], 'VALIDATION_ERROR');
        expect(error['fields'], isNotEmpty);
      }
    });

    test('requires a session and manager role for every management endpoint', () async {
      final unauthenticated = await send(handler, 'GET', '/api/v1/cafes/1/manage/rewards');
      expect(unauthenticated.statusCode, 401);

      for (final token in [demoCustomerToken, demoCashierToken]) {
        final response = await send(
          handler,
          'GET',
          '/api/v1/cafes/1/manage/rewards',
          token: token,
        );
        expect(response.statusCode, 403);
      }
    });

    test('manager cannot manage another cafe or move a reward across cafes', () async {
      final wrongCafe = await send(
        handler,
        'GET',
        '/api/v1/cafes/2/manage/rewards',
        token: demoManagerToken,
      );
      expect(wrongCafe.statusCode, 403);

      final crossCafeReward = await send(
        handler,
        'POST',
        '/api/v1/cafes/2/manage/rewards',
        token: demoOtherManagerToken,
        body: {'name': 'Other cafe reward', 'pointsCost': 20},
      );
      final id = ((await json(crossCafeReward))['reward'] as Map<String, dynamic>)['id'];
      final outOfScope = await send(
        handler,
        'PATCH',
        '/api/v1/cafes/1/manage/rewards/$id',
        token: demoManagerToken,
        body: {'name': 'Stolen reward'},
      );
      expect(outOfScope.statusCode, 404);
    });
  });

  group('redemption safeguards', () {
    test('paused reward cannot create a new redemption request', () async {
      await patchStatus(handler, 1, false);
      final response = await requestReward(handler, 1);
      expect(response.statusCode, 409);
      expect(((await json(response))['error'] as Map)['code'], 'REWARD_UNAVAILABLE');
    });

    test('pending confirmation fails if reward is paused', () async {
      final pending = await requestReward(handler, 1);
      final token = (await json(pending))['token'] as String;
      await patchStatus(handler, 1, false);

      final confirmation = await confirm(handler, token);
      expect(confirmation.statusCode, 409);
      expect(((await json(confirmation))['error'] as Map)['code'], 'REWARD_UNAVAILABLE');
      expect(database.db.select('SELECT COUNT(*) AS count FROM redemptions').first['count'], 0);
    });

    test('pending confirmation fails if reward cost changes', () async {
      final pending = await requestReward(handler, 1);
      final token = (await json(pending))['token'] as String;
      await send(
        handler,
        'PATCH',
        '/api/v1/cafes/1/manage/rewards/1',
        token: demoManagerToken,
        body: {'pointsCost': 31},
      );

      final confirmation = await confirm(handler, token);
      expect(confirmation.statusCode, 409);
      expect(((await json(confirmation))['error'] as Map)['code'], 'REWARD_CHANGED');
    });

    test('confirmed history keeps original name and points after reward edits', () async {
      final pending = await requestReward(handler, 1);
      final token = (await json(pending))['token'] as String;
      final confirmation = await confirm(handler, token);
      expect(confirmation.statusCode, 201);

      await send(
        handler,
        'PATCH',
        '/api/v1/cafes/1/manage/rewards/1',
        token: demoManagerToken,
        body: {'name': 'Renamed latte', 'pointsCost': 99},
      );
      final history = database.db.select(
        'SELECT reward_name_snapshot, points_spent FROM redemptions WHERE reward_id = 1',
      ).first;
      expect(history['reward_name_snapshot'], 'Free iced latte');
      expect(history['points_spent'], 20);
    });
  });

  test('file database persists changes after reopening', () {
    final directory = Directory.systemTemp.createTempSync('pherk_rewards_test_');
    final path = '${directory.path}${Platform.pathSeparator}test.sqlite3';
    try {
      final first = LoyaltyDatabase.file(path)
        ..migrate()
        ..seedDemo();
      first.db.execute(
        "UPDATE rewards SET name = 'Persistent reward' WHERE id = 1",
      );
      first.dispose();

      final reopened = LoyaltyDatabase.file(path)..migrate();
      expect(reopened.db.select('SELECT name FROM rewards WHERE id = 1').first['name'], 'Persistent reward');
      reopened.dispose();
    } finally {
      directory.deleteSync(recursive: true);
    }
  });
}

Future<Response> send(
  Handler handler,
  String method,
  String path, {
  String? token,
  Map<String, Object?>? body,
}) async {
  return await handler(Request(
    method,
    Uri.parse('http://localhost$path'),
    headers: {
      if (token != null) 'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    },
    body: body == null ? null : jsonEncode(body),
  ));
}

Future<Map<String, dynamic>> json(Response response) async =>
    jsonDecode(await response.readAsString()) as Map<String, dynamic>;

Future<Response> patchStatus(Handler handler, int rewardId, bool active) => send(
      handler,
      'PATCH',
      '/api/v1/cafes/1/manage/rewards/$rewardId',
      token: demoManagerToken,
      body: {'isActive': active},
    );

Future<Response> requestReward(Handler handler, int rewardId) => send(
      handler,
      'POST',
      '/api/v1/cafes/1/redemption-requests',
      token: demoCustomerToken,
      body: {'rewardId': rewardId},
    );

Future<Response> confirm(Handler handler, String token) => send(
      handler,
      'POST',
      '/api/v1/cafes/1/redemptions',
      token: demoCashierToken,
      body: {'token': token},
    );
