import 'dart:convert';
import 'dart:math';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';

import 'database.dart';

class ApiException implements Exception {
  const ApiException(this.status, this.code, this.message, {this.fields});

  final int status;
  final String code;
  final String message;
  final Map<String, String>? fields;
}

class LoyaltyApi {
  LoyaltyApi(this.database, {DateTime Function()? clock})
    : _clock = clock ?? (() => DateTime.now().toUtc());

  final LoyaltyDatabase database;
  final DateTime Function() _clock;
  final Random _random = Random.secure();

  Handler get handler => const Pipeline()
      .addMiddleware(logRequests())
      .addMiddleware(_corsMiddleware())
      .addMiddleware(_errorMiddleware())
      .addHandler(_route);

  Middleware _errorMiddleware() =>
      (inner) => (request) async {
        try {
          return await inner(request);
        } on ApiException catch (error) {
          return _json(error.status, {
            'error': {
              'code': error.code,
              'message': error.message,
              if (error.fields != null) 'fields': error.fields,
            },
          });
        } on FormatException {
          return _json(400, {
            'error': {
              'code': 'INVALID_JSON',
              'message': 'The request body must contain valid JSON.',
            },
          });
        } on SqliteException catch (error) {
          // Constraints are expected to be caught by validation. Do not expose
          // SQL statements, paths, or database internals to API consumers.
          return _json(400, {
            'error': {
              'code': 'INVALID_REQUEST',
              'message': error.extendedResultCode == 787
                  ? 'The request references an invalid resource.'
                  : 'The request could not be saved.',
            },
          });
        } catch (_) {
          return _json(500, {
            'error': {
              'code': 'INTERNAL_ERROR',
              'message': 'An unexpected error occurred.',
            },
          });
        }
      };

  Middleware _corsMiddleware() =>
      (inner) => (request) async {
        if (request.method == 'OPTIONS') {
          return Response.ok('', headers: _corsHeaders);
        }
        final response = await inner(request);
        return response.change(headers: {...response.headers, ..._corsHeaders});
      };

  static const _corsHeaders = {
    'access-control-allow-origin': '*',
    'access-control-allow-methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS',
    'access-control-allow-headers': 'Authorization, Content-Type',
  };

  Future<Response> _route(Request request) async {
    if (request.method == 'GET' && request.url.path == 'health') {
      return _json(200, {'status': 'ok'});
    }

    final segments = request.url.pathSegments;
    if (segments.length == 3 && segments[0] == 'api' && segments[1] == 'v1') {
      if (segments[2] == 'accounts' && request.method == 'POST') {
        return _createAccount(request);
      }
      if (segments[2] == 'sessions' && request.method == 'POST') {
        return _createSession(request);
      }
      if (segments[2] == 'me' && request.method == 'GET') {
        return _me(_authenticate(request));
      }
      if (segments[2] == 'cafes' && request.method == 'GET') {
        return _listCafes(request);
      }
    }
    if (segments.length == 4 &&
        segments[0] == 'api' &&
        segments[1] == 'v1' &&
        segments[2] == 'sessions' &&
        segments[3] == 'current' &&
        request.method == 'DELETE') {
      return _logout(request);
    }
    if (segments.length < 4 ||
        segments[0] != 'api' ||
        segments[1] != 'v1' ||
        segments[2] != 'cafes') {
      throw const ApiException(404, 'NOT_FOUND', 'Route not found.');
    }
    final cafeId = int.tryParse(segments[3]);
    if (cafeId == null || cafeId <= 0) {
      throw const ApiException(404, 'CAFE_NOT_FOUND', 'Café not found.');
    }
    _ensureCafe(cafeId);

    if (segments.length == 4 && request.method == 'GET') {
      return _cafeDetail(request, cafeId);
    }

    if (segments.length == 5 && segments[4] == 'membership') {
      final accountId = _authenticate(request);
      if (request.method == 'GET') return _membership(cafeId, accountId);
      if (request.method == 'POST') return _joinCafe(cafeId, accountId);
    }

    if (segments.length == 6 &&
        segments[4] == 'membership' &&
        segments[5] == 'activity' &&
        request.method == 'GET') {
      return _activity(cafeId, _authenticate(request));
    }

    if (segments.length == 6 &&
        segments[4] == 'members' &&
        segments[5] == 'lookup' &&
        request.method == 'POST') {
      final accountId = _authenticate(request);
      _requireRole(accountId, cafeId, managerOnly: false);
      return _lookupMember(request, cafeId);
    }

    if (segments.length == 5 &&
        segments[4] == 'purchases' &&
        request.method == 'POST') {
      final accountId = _authenticate(request);
      _requireRole(accountId, cafeId, managerOnly: false);
      return _recordPurchase(request, cafeId, accountId);
    }

    if (segments.length == 5 && segments[4] == 'earning-rule') {
      final accountId = _authenticate(request);
      _requireRole(accountId, cafeId, managerOnly: true);
      if (request.method == 'GET') return _earningRule(cafeId);
      if (request.method == 'PUT') return _updateEarningRule(request, cafeId);
    }

    if (segments.length == 5 &&
        segments[4] == 'dashboard' &&
        request.method == 'GET') {
      final accountId = _authenticate(request);
      _requireRole(accountId, cafeId, managerOnly: true);
      return _dashboard(cafeId);
    }

    if (segments.length == 5 &&
        segments[4] == 'redemption-preview' &&
        request.method == 'POST') {
      final accountId = _authenticate(request);
      _requireRole(accountId, cafeId, managerOnly: false);
      return _redemptionPreview(request, cafeId);
    }

    if (segments.length == 7 &&
        segments[4] == 'manage' &&
        segments[5] == 'rewards') {
      final rewardId = int.tryParse(segments[6]);
      if (request.method == 'PATCH' && rewardId != null) {
        final accountId = _authenticate(request);
        _requireRole(accountId, cafeId, managerOnly: true);
        return _updateReward(request, cafeId, rewardId);
      }
    }

    if (segments.length == 6 &&
        segments[4] == 'manage' &&
        segments[5] == 'rewards') {
      final accountId = _authenticate(request);
      _requireRole(accountId, cafeId, managerOnly: true);
      if (request.method == 'GET') return _listManagedRewards(cafeId);
      if (request.method == 'POST') return _createReward(request, cafeId);
    }

    if (segments.length == 5 &&
        segments[4] == 'rewards' &&
        request.method == 'GET') {
      return _listActiveRewards(request, cafeId);
    }

    if (segments.length == 5 &&
        segments[4] == 'redemption-requests' &&
        request.method == 'POST') {
      final accountId = _authenticate(request);
      return _createRedemptionRequest(request, cafeId, accountId);
    }

    if (segments.length == 5 &&
        segments[4] == 'redemptions' &&
        request.method == 'POST') {
      final accountId = _authenticate(request);
      _requireRole(accountId, cafeId, managerOnly: false);
      return _confirmRedemption(request, cafeId);
    }

    throw const ApiException(404, 'NOT_FOUND', 'Route not found.');
  }

  Future<Response> _createAccount(Request request) async {
    final body = await _body(request);
    final name = body['name'];
    final email = body['email'];
    final password = body['password'];
    final fields = <String, String>{};
    if (name is! String || name.trim().length < 2) {
      fields['name'] = 'Enter your name.';
    }
    final normalizedEmail = email is String ? email.trim().toLowerCase() : '';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(normalizedEmail)) {
      fields['email'] = 'Enter a valid email address.';
    }
    if (password is! String ||
        password.length < 8 ||
        !RegExp('[A-Z]').hasMatch(password) ||
        !RegExp('[0-9]').hasMatch(password)) {
      fields['password'] =
          'Use at least 8 characters with a capital and a number.';
    }
    if (fields.isNotEmpty) {
      throw ApiException(
        400,
        'VALIDATION_ERROR',
        'Please correct the highlighted fields.',
        fields: fields,
      );
    }
    if (database.db.select('SELECT 1 FROM accounts WHERE lower(email) = ?', [
      normalizedEmail,
    ]).isNotEmpty) {
      throw const ApiException(
        409,
        'DUPLICATE_EMAIL',
        'An account already uses that email.',
      );
    }
    database.db.execute(
      'INSERT INTO accounts(email, display_name, password_hash) VALUES (?, ?, ?)',
      [
        normalizedEmail,
        (name as String).trim(),
        hashPassword(password as String),
      ],
    );
    return _json(201, {
      'account': {
        'id': database.db.lastInsertRowId,
        'name': name.trim(),
        'email': normalizedEmail,
      },
    });
  }

  Future<Response> _createSession(Request request) async {
    final body = await _body(request);
    final email = body['email'];
    final password = body['password'];
    if (email is! String || password is! String) {
      throw const ApiException(
        400,
        'VALIDATION_ERROR',
        'Email and password are required.',
      );
    }
    final rows = database.db.select(
      'SELECT * FROM accounts WHERE lower(email) = ?',
      [email.trim().toLowerCase()],
    );
    if (rows.isEmpty ||
        rows.first['password_hash'] == null ||
        !verifyPassword(password, rows.first['password_hash'] as String)) {
      throw const ApiException(
        401,
        'INVALID_CREDENTIALS',
        'Email or password is incorrect.',
      );
    }
    final token = randomHex(32);
    database.db.execute(
      'INSERT INTO sessions(token_hash, account_id, expires_at) VALUES (?, ?, ?)',
      [
        hashSecret(token),
        rows.first['id'],
        _clock().add(const Duration(hours: 12)).toIso8601String(),
      ],
    );
    return _json(201, {
      'token': token,
      'user': _accountJson(rows.first['id'] as int),
    });
  }

  Response _me(int accountId) => _json(200, {'user': _accountJson(accountId)});

  Map<String, Object?> _accountJson(int accountId) {
    final account = database.db.select(
      'SELECT id, email, display_name FROM accounts WHERE id = ?',
      [accountId],
    ).first;
    final roles = database.db.select(
      'SELECT cafe_id, role FROM staff WHERE account_id = ? ORDER BY cafe_id',
      [accountId],
    );
    return {
      'id': account['id'],
      'email': account['email'],
      'name': account['display_name'],
      'roles': [
        for (final role in roles)
          {'cafeId': role['cafe_id'], 'role': role['role']},
      ],
    };
  }

  Response _logout(Request request) {
    _authenticate(request);
    final token = request.headers['authorization']!.substring(7).trim();
    database.db.execute('DELETE FROM sessions WHERE token_hash = ?', [
      hashSecret(token),
    ]);
    return Response(204, headers: _corsHeaders);
  }

  Response _listCafes(Request request) {
    final accountId = _optionalAccount(request);
    final rows = database.db.select(
      '''SELECT c.*,
      m.public_member_id, m.points_balance
      FROM cafes c LEFT JOIN memberships m ON m.cafe_id=c.id AND m.account_id=?
      ORDER BY c.id''',
      [accountId ?? -1],
    );
    return _json(200, {
      'cafes': [for (final row in rows) _cafeJson(row)],
    });
  }

  Response _cafeDetail(Request request, int cafeId) {
    final accountId = _optionalAccount(request);
    final rows = database.db.select(
      '''SELECT c.*, m.public_member_id, m.points_balance
      FROM cafes c LEFT JOIN memberships m ON m.cafe_id=c.id AND m.account_id=? WHERE c.id=?''',
      [accountId ?? -1, cafeId],
    );
    return _json(200, {'cafe': _cafeJson(rows.first)});
  }

  Map<String, Object?> _cafeJson(Row row) => {
    'id': row['id'],
    'name': row['name'],
    'location': row['location'],
    'description': row['description'],
    'isMember': row['public_member_id'] != null,
    'memberId': row['public_member_id'],
    'pointsBalance': row['points_balance'] ?? 0,
  };

  Response _membership(int cafeId, int accountId) {
    final rows = database.db.select(
      'SELECT * FROM memberships WHERE cafe_id=? AND account_id=?',
      [cafeId, accountId],
    );
    if (rows.isEmpty) {
      throw const ApiException(
        404,
        'MEMBERSHIP_NOT_FOUND',
        'You have not joined this cafe.',
      );
    }
    return _json(200, {'membership': _membershipJson(rows.first)});
  }

  Response _joinCafe(int cafeId, int accountId) {
    final existing = database.db.select(
      'SELECT * FROM memberships WHERE cafe_id=? AND account_id=?',
      [cafeId, accountId],
    );
    if (existing.isNotEmpty) {
      return _json(200, {'membership': _membershipJson(existing.first)});
    }
    String publicId;
    do {
      publicId = 'M${1000 + _random.nextInt(9000)}';
    } while (database.db.select(
      'SELECT 1 FROM memberships WHERE public_member_id=?',
      [publicId],
    ).isNotEmpty);
    database.db.execute(
      'INSERT INTO memberships(cafe_id, account_id, points_balance, public_member_id) VALUES (?, ?, 0, ?)',
      [cafeId, accountId, publicId],
    );
    final row = database.db
        .select('SELECT * FROM memberships WHERE id=last_insert_rowid()')
        .first;
    return _json(201, {'membership': _membershipJson(row)});
  }

  Map<String, Object?> _membershipJson(Row row) => {
    'id': row['id'],
    'cafeId': row['cafe_id'],
    'memberId': row['public_member_id'],
    'pointsBalance': row['points_balance'],
    'qrPayload': 'PHERK_MEMBER:${row['public_member_id']}',
  };

  int? _optionalAccount(Request request) {
    if (request.headers['authorization'] == null) return null;
    return _authenticate(request);
  }

  void _ensureCafe(int cafeId) {
    if (database.db.select('SELECT 1 FROM cafes WHERE id = ?', [
      cafeId,
    ]).isEmpty) {
      throw const ApiException(404, 'CAFE_NOT_FOUND', 'Café not found.');
    }
  }

  int _authenticate(Request request) {
    final authorization = request.headers['authorization'];
    if (authorization == null || !authorization.startsWith('Bearer ')) {
      throw const ApiException(
        401,
        'UNAUTHENTICATED',
        'A valid session is required.',
      );
    }
    final token = authorization.substring(7).trim();
    if (token.isEmpty) {
      throw const ApiException(
        401,
        'UNAUTHENTICATED',
        'A valid session is required.',
      );
    }
    final rows = database.db.select(
      'SELECT account_id, expires_at FROM sessions WHERE token_hash = ?',
      [hashSecret(token)],
    );
    if (rows.isEmpty ||
        DateTime.parse(rows.first['expires_at'] as String).isBefore(_clock())) {
      throw const ApiException(
        401,
        'UNAUTHENTICATED',
        'The session is invalid or expired.',
      );
    }
    return rows.first['account_id'] as int;
  }

  void _requireRole(int accountId, int cafeId, {required bool managerOnly}) {
    final rows = database.db.select(
      'SELECT role FROM staff WHERE account_id = ? AND cafe_id = ?',
      [accountId, cafeId],
    );
    final allowed =
        rows.isNotEmpty && (!managerOnly || rows.first['role'] == 'manager');
    if (!allowed) {
      throw const ApiException(
        403,
        'FORBIDDEN',
        'You do not have permission for this café.',
      );
    }
  }

  Response _listManagedRewards(int cafeId) {
    final rows = database.db.select(
      'SELECT * FROM rewards WHERE cafe_id = ? ORDER BY created_at DESC, id DESC',
      [cafeId],
    );
    return _json(200, {'rewards': rows.map(_rewardJson).toList()});
  }

  Response _listActiveRewards(Request request, int cafeId) {
    final accountId = _optionalAccount(request);
    final membership = accountId == null
        ? const <Row>[]
        : database.db.select(
            'SELECT points_balance FROM memberships WHERE cafe_id=? AND account_id=?',
            [cafeId, accountId],
          );
    final balance = membership.isEmpty
        ? 0
        : membership.first['points_balance'] as int;
    final rows = database.db.select(
      'SELECT * FROM rewards WHERE cafe_id = ? AND is_active = 1 ORDER BY id',
      [cafeId],
    );
    return _json(200, {
      'rewards': [
        for (final row in rows)
          {
            ..._rewardJson(row),
            'eligibility': membership.isEmpty
                ? 'JOIN_REQUIRED'
                : balance >= (row['points_cost'] as int)
                ? 'ELIGIBLE'
                : 'INSUFFICIENT_POINTS',
            'pointsBalance': balance,
          },
      ],
    });
  }

  Future<Response> _createReward(Request request, int cafeId) async {
    final body = await _body(request);
    final values = _validateReward(body, partial: false);
    final timestamp = _clock().toIso8601String();
    database.db.execute(
      '''INSERT INTO rewards(cafe_id, name, description, points_cost, is_active, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?)''',
      [
        cafeId,
        values['name'],
        values['description'],
        values['pointsCost'],
        values['isActive'] == false ? 0 : 1,
        timestamp,
        timestamp,
      ],
    );
    final row = database.db
        .select('SELECT * FROM rewards WHERE id = last_insert_rowid()')
        .first;
    return _json(201, {'reward': _rewardJson(row)});
  }

  Future<Response> _updateReward(
    Request request,
    int cafeId,
    int rewardId,
  ) async {
    final existing = database.db.select(
      'SELECT * FROM rewards WHERE id = ? AND cafe_id = ?',
      [rewardId, cafeId],
    );
    if (existing.isEmpty) {
      throw const ApiException(404, 'REWARD_NOT_FOUND', 'Reward not found.');
    }
    final body = await _body(request);
    final values = _validateReward(body, partial: true);
    if (values.isEmpty) {
      throw const ApiException(
        400,
        'VALIDATION_ERROR',
        'At least one editable field is required.',
      );
    }
    final current = existing.first;
    database.db.execute(
      '''UPDATE rewards
         SET name = ?, description = ?, points_cost = ?, is_active = ?, updated_at = ?
         WHERE id = ? AND cafe_id = ?''',
      [
        values['name'] ?? current['name'],
        values.containsKey('description')
            ? values['description']
            : current['description'],
        values['pointsCost'] ?? current['points_cost'],
        values.containsKey('isActive')
            ? (values['isActive'] == true ? 1 : 0)
            : current['is_active'],
        _clock().toIso8601String(),
        rewardId,
        cafeId,
      ],
    );
    final updated = database.db.select(
      'SELECT * FROM rewards WHERE id = ? AND cafe_id = ?',
      [rewardId, cafeId],
    ).first;
    return _json(200, {'reward': _rewardJson(updated)});
  }

  Future<Response> _createRedemptionRequest(
    Request request,
    int cafeId,
    int accountId,
  ) async {
    final body = await _body(request);
    final rewardId = body['rewardId'];
    if (rewardId is! int || rewardId <= 0) {
      throw const ApiException(
        400,
        'VALIDATION_ERROR',
        'A valid reward is required.',
        fields: {'rewardId': 'Select a valid reward.'},
      );
    }
    final membership = database.db.select(
      'SELECT * FROM memberships WHERE cafe_id = ? AND account_id = ?',
      [cafeId, accountId],
    );
    if (membership.isEmpty) {
      throw const ApiException(
        403,
        'MEMBERSHIP_REQUIRED',
        'Join this café before redeeming rewards.',
      );
    }
    final rewards = database.db.select(
      'SELECT * FROM rewards WHERE id = ? AND cafe_id = ?',
      [rewardId, cafeId],
    );
    if (rewards.isEmpty) {
      throw const ApiException(404, 'REWARD_NOT_FOUND', 'Reward not found.');
    }
    final reward = rewards.first;
    if (reward['is_active'] != 1) {
      throw const ApiException(
        409,
        'REWARD_UNAVAILABLE',
        'This reward is currently paused.',
      );
    }
    final cost = reward['points_cost'] as int;
    if ((membership.first['points_balance'] as int) < cost) {
      throw const ApiException(
        409,
        'INSUFFICIENT_POINTS',
        'There are not enough points for this reward.',
      );
    }
    final rawToken = List.generate(
      32,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final now = _clock();
    database.db.execute(
      '''INSERT INTO redemption_requests(
           cafe_id, membership_id, reward_id, token_hash, reward_name_snapshot,
           points_cost_snapshot, created_at, expires_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?)''',
      [
        cafeId,
        membership.first['id'],
        rewardId,
        hashSecret(rawToken),
        reward['name'],
        cost,
        now.toIso8601String(),
        now.add(const Duration(minutes: 5)).toIso8601String(),
      ],
    );
    return _json(201, {
      'token': rawToken,
      'qrPayload': 'PHERK_REWARD:$rawToken',
      'expiresAt': now.add(const Duration(minutes: 5)).toIso8601String(),
      'serverTime': now.toIso8601String(),
    });
  }

  Future<Response> _confirmRedemption(Request request, int cafeId) async {
    final body = await _body(request);
    final token = body['token'];
    if (token is! String || token.trim().isEmpty) {
      throw const ApiException(
        400,
        'VALIDATION_ERROR',
        'A redemption token is required.',
        fields: {'token': 'Enter a valid token.'},
      );
    }
    final rows = database.db.select(
      '''SELECT rr.*, r.name AS current_name, r.points_cost AS current_cost,
                r.is_active, m.points_balance
         FROM redemption_requests rr
         JOIN rewards r ON r.id = rr.reward_id AND r.cafe_id = rr.cafe_id
         JOIN memberships m ON m.id = rr.membership_id
         WHERE rr.token_hash = ? AND rr.cafe_id = ?''',
      [hashSecret(token.replaceFirst('PHERK_REWARD:', '')), cafeId],
    );
    if (rows.isEmpty) {
      throw const ApiException(
        404,
        'REDEMPTION_NOT_FOUND',
        'Redemption request not found.',
      );
    }
    final pending = rows.first;
    if (pending['consumed_at'] != null) {
      final prior = database.db.select(
        'SELECT id FROM redemptions WHERE request_id = ?',
        [pending['id']],
      );
      if (prior.isNotEmpty) {
        return _json(200, {
          'redemptionId': prior.first['id'],
          'replayed': true,
        });
      }
      throw const ApiException(
        409,
        'QR_ALREADY_USED',
        'This redemption code was already used.',
      );
    }
    if (DateTime.parse(pending['expires_at'] as String).isBefore(_clock())) {
      throw const ApiException(
        410,
        'QR_EXPIRED',
        'This redemption code has expired.',
      );
    }
    if (pending['is_active'] != 1) {
      throw const ApiException(
        409,
        'REWARD_UNAVAILABLE',
        'This reward is currently paused.',
      );
    }
    if (pending['current_cost'] != pending['points_cost_snapshot']) {
      throw const ApiException(
        409,
        'REWARD_CHANGED',
        'The reward cost changed. Request a new code.',
      );
    }
    final cost = pending['points_cost_snapshot'] as int;
    if ((pending['points_balance'] as int) < cost) {
      throw const ApiException(
        409,
        'INSUFFICIENT_POINTS',
        'There are not enough points for this reward.',
      );
    }

    database.db.execute('BEGIN IMMEDIATE');
    try {
      final currentRows = database.db.select(
        '''SELECT rr.*, r.points_cost AS current_cost, r.is_active, m.points_balance
           FROM redemption_requests rr
           JOIN rewards r ON r.id = rr.reward_id AND r.cafe_id = rr.cafe_id
           JOIN memberships m ON m.id = rr.membership_id AND m.cafe_id = rr.cafe_id
           WHERE rr.id = ? AND rr.cafe_id = ?''',
        [pending['id'], cafeId],
      );
      if (currentRows.isEmpty) {
        throw const ApiException(
          404,
          'REDEMPTION_NOT_FOUND',
          'Redemption request not found.',
        );
      }
      final current = currentRows.first;
      if (current['consumed_at'] != null) {
        throw const ApiException(
          409,
          'QR_ALREADY_USED',
          'This redemption code was already used.',
        );
      }
      if (current['is_active'] != 1) {
        throw const ApiException(
          409,
          'REWARD_UNAVAILABLE',
          'This reward is currently paused.',
        );
      }
      if (current['current_cost'] != current['points_cost_snapshot']) {
        throw const ApiException(
          409,
          'REWARD_CHANGED',
          'The reward cost changed. Request a new code.',
        );
      }
      if ((current['points_balance'] as int) < cost) {
        throw const ApiException(
          409,
          'INSUFFICIENT_POINTS',
          'There are not enough points for this reward.',
        );
      }
      // The write lock plus guarded update makes confirmation single-use and
      // prevents a balance from becoming negative.
      database.db.execute(
        '''UPDATE memberships SET points_balance = points_balance - ?
           WHERE id = ? AND points_balance >= ?''',
        [cost, pending['membership_id'], cost],
      );
      if (database.db.updatedRows != 1) {
        throw const ApiException(
          409,
          'INSUFFICIENT_POINTS',
          'There are not enough points for this reward.',
        );
      }
      final now = _clock().toIso8601String();
      database.db.execute(
        '''INSERT INTO redemptions(cafe_id, membership_id, reward_id, request_id,
             reward_name_snapshot, points_spent, confirmed_at, cashier_account_id)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?)''',
        [
          cafeId,
          pending['membership_id'],
          pending['reward_id'],
          pending['id'],
          pending['reward_name_snapshot'],
          cost,
          now,
          _authenticate(request),
        ],
      );
      final redemptionId = database.db.lastInsertRowId;
      database.db.execute(
        '''INSERT INTO points(cafe_id, membership_id, type, delta, redemption_id, description, created_at)
           VALUES (?, ?, 'redeemed', ?, ?, ?, ?)''',
        [
          cafeId,
          pending['membership_id'],
          -cost,
          redemptionId,
          pending['reward_name_snapshot'],
          now,
        ],
      );
      database.db.execute(
        'UPDATE redemption_requests SET consumed_at = ? WHERE id = ? AND consumed_at IS NULL',
        [now, pending['id']],
      );
      if (database.db.updatedRows != 1) {
        throw const ApiException(
          409,
          'QR_ALREADY_USED',
          'This redemption code was already used.',
        );
      }
      database.db.execute('COMMIT');
      return _json(201, {'redemptionId': redemptionId, 'pointsSpent': cost});
    } catch (_) {
      database.db.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<Response> _lookupMember(Request request, int cafeId) async {
    final body = await _body(request);
    final raw = body['memberId'] ?? body['qrPayload'];
    if (raw is! String || raw.trim().isEmpty) {
      throw const ApiException(
        400,
        'VALIDATION_ERROR',
        'A member ID or member QR is required.',
      );
    }
    final value = raw.trim();
    if (value.startsWith('PHERK_REWARD:')) {
      throw const ApiException(
        400,
        'WRONG_QR_TYPE',
        'Scan a membership QR, not a reward QR.',
      );
    }
    final memberId = value.startsWith('PHERK_MEMBER:')
        ? value.substring(13)
        : value.toUpperCase();
    final rows = database.db.select(
      '''SELECT m.public_member_id, m.points_balance, a.display_name
      FROM memberships m JOIN accounts a ON a.id=m.account_id
      WHERE m.cafe_id=? AND m.public_member_id=?''',
      [cafeId, memberId],
    );
    if (rows.isEmpty) {
      throw const ApiException(
        404,
        'MEMBER_NOT_FOUND',
        'Member not found for this cafe.',
      );
    }
    final row = rows.first;
    return _json(200, {
      'member': {
        'memberId': row['public_member_id'],
        'name': row['display_name'],
        'pointsBalance': row['points_balance'],
      },
    });
  }

  Future<Response> _recordPurchase(
    Request request,
    int cafeId,
    int cashierId,
  ) async {
    final body = await _body(request);
    final memberId = body['memberId'];
    final amount = body['amountCents'];
    final receipt = body['receiptReference'];
    final fields = <String, String>{};
    if (memberId is! String || memberId.trim().isEmpty) {
      fields['memberId'] = 'Member ID is required.';
    }
    if (amount is! int || amount <= 0 || amount > 100000000) {
      fields['amountCents'] = 'Enter a positive amount in cents.';
    }
    if (receipt is! String ||
        receipt.trim().isEmpty ||
        receipt.trim().length > 80) {
      fields['receiptReference'] = 'Receipt reference is required.';
    }
    if (fields.isNotEmpty) {
      throw ApiException(
        400,
        'VALIDATION_ERROR',
        'Please correct the highlighted fields.',
        fields: fields,
      );
    }
    final normalized = (receipt as String).trim().toUpperCase();
    final memberRows = database.db.select(
      'SELECT * FROM memberships WHERE cafe_id=? AND public_member_id=?',
      [cafeId, (memberId as String).trim().toUpperCase()],
    );
    if (memberRows.isEmpty) {
      throw const ApiException(
        404,
        'MEMBER_NOT_FOUND',
        'Member not found for this cafe.',
      );
    }
    final member = memberRows.first;
    final prior = database.db.select(
      'SELECT * FROM purchases WHERE cafe_id=? AND receipt_normalized=?',
      [cafeId, normalized],
    );
    if (prior.isNotEmpty) {
      final purchase = prior.first;
      if (purchase['membership_id'] != member['id'] ||
          purchase['amount_cents'] != amount) {
        throw const ApiException(
          409,
          'RECEIPT_CONFLICT',
          'That receipt was already used for a different purchase.',
        );
      }
      return _json(200, {
        'purchase': _purchaseJson(purchase, member['points_balance'] as int),
        'replayed': true,
      });
    }
    final rule = database.db.select(
      'SELECT * FROM cafe_earning_rules WHERE cafe_id=?',
      [cafeId],
    ).first;
    final rate = rule['points_per_dollar'] as int;
    final numerator = (amount as int) * rate;
    final award = rule['rounding_mode'] == 'HALF_UP'
        ? (numerator + 50) ~/ 100
        : numerator ~/ 100;
    database.db.execute('BEGIN IMMEDIATE');
    try {
      final timestamp = _clock().toIso8601String();
      database.db.execute(
        '''INSERT INTO purchases(cafe_id, membership_id, cashier_account_id,
        amount_cents, receipt_reference, receipt_normalized, awarded_points, rate_snapshot,
        rounding_snapshot, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)''',
        [
          cafeId,
          member['id'],
          cashierId,
          amount,
          receipt.trim(),
          normalized,
          award,
          rate,
          rule['rounding_mode'],
          timestamp,
        ],
      );
      final purchaseId = database.db.lastInsertRowId;
      if (award > 0) {
        database.db.execute(
          'UPDATE memberships SET points_balance=points_balance+? WHERE id=?',
          [award, member['id']],
        );
        database.db.execute(
          '''INSERT INTO points(cafe_id, membership_id, type, delta, purchase_id, description, created_at)
          VALUES (?, ?, 'earned', ?, ?, 'Counter purchase', ?)''',
          [cafeId, member['id'], award, purchaseId, timestamp],
        );
      }
      database.db.execute('COMMIT');
      final purchase = database.db.select(
        'SELECT * FROM purchases WHERE id=?',
        [purchaseId],
      ).first;
      final currentBalance = database.db.select(
        'SELECT points_balance FROM memberships WHERE id=?',
        [member['id']],
      ).first['points_balance'] as int;
      return _json(201, {
        'purchase': _purchaseJson(
          purchase,
          currentBalance,
        ),
        'replayed': false,
      });
    } on SqliteException catch (error) {
      database.db.execute('ROLLBACK');
      if (error.extendedResultCode == 2067 || error.resultCode == 19) {
        final raced = database.db.select(
          'SELECT * FROM purchases WHERE cafe_id=? AND receipt_normalized=?',
          [cafeId, normalized],
        );
        if (raced.isNotEmpty &&
            raced.first['membership_id'] == member['id'] &&
            raced.first['amount_cents'] == amount) {
          final balance =
              database.db.select(
                    'SELECT points_balance FROM memberships WHERE id=?',
                    [member['id']],
                  ).first['points_balance']
                  as int;
          return _json(200, {
            'purchase': _purchaseJson(raced.first, balance),
            'replayed': true,
          });
        }
        throw const ApiException(
          409,
          'RECEIPT_CONFLICT',
          'That receipt was already used for a different purchase.',
        );
      }
      rethrow;
    } catch (_) {
      database.db.execute('ROLLBACK');
      rethrow;
    }
  }

  Map<String, Object?> _purchaseJson(Row row, int balance) => {
    'id': row['id'],
    'receiptReference': row['receipt_reference'],
    'amountCents': row['amount_cents'],
    'awardedPoints': row['awarded_points'],
    'pointsBalance': balance,
    'createdAt': row['created_at'],
  };

  Response _earningRule(int cafeId) {
    final row = database.db.select(
      'SELECT * FROM cafe_earning_rules WHERE cafe_id=?',
      [cafeId],
    ).first;
    return _json(200, {'earningRule': _ruleJson(row)});
  }

  Future<Response> _updateEarningRule(Request request, int cafeId) async {
    final body = await _body(request);
    final rate = body['pointsPerDollar'];
    final mode = body['roundingMode'];
    if (rate is! int || rate <= 0 || (mode != 'FLOOR' && mode != 'HALF_UP')) {
      throw const ApiException(
        400,
        'VALIDATION_ERROR',
        'Use a positive whole-number rate and FLOOR or HALF_UP.',
      );
    }
    database.db.execute(
      '''INSERT INTO cafe_earning_rules(cafe_id, points_per_dollar, rounding_mode, updated_at)
      VALUES (?, ?, ?, ?) ON CONFLICT(cafe_id) DO UPDATE SET points_per_dollar=excluded.points_per_dollar,
      rounding_mode=excluded.rounding_mode, updated_at=excluded.updated_at''',
      [cafeId, rate, mode, _clock().toIso8601String()],
    );
    return _earningRule(cafeId);
  }

  Map<String, Object?> _ruleJson(Row row) => {
    'cafeId': row['cafe_id'],
    'pointsPerDollar': row['points_per_dollar'],
    'roundingMode': row['rounding_mode'],
    'updatedAt': row['updated_at'],
  };

  Response _activity(int cafeId, int accountId) {
    final memberships = database.db.select(
      'SELECT * FROM memberships WHERE cafe_id=? AND account_id=?',
      [cafeId, accountId],
    );
    if (memberships.isEmpty) {
      throw const ApiException(
        404,
        'MEMBERSHIP_NOT_FOUND',
        'You have not joined this cafe.',
      );
    }
    final member = memberships.first;
    final entries = database.db.select(
      '''SELECT id, type, delta, description, created_at FROM points
      WHERE cafe_id=? AND membership_id=? ORDER BY created_at DESC, id DESC LIMIT 100''',
      [cafeId, member['id']],
    );
    return _json(200, {
      'pointsBalance': member['points_balance'],
      'activity': [
        for (final row in entries)
          {
            'id': row['id'],
            'type': row['type'],
            'delta': row['delta'],
            'description': row['description'],
            'createdAt': row['created_at'],
          },
      ],
    });
  }

  Response _dashboard(int cafeId) {
    int count(String sql) =>
        database.db.select(sql, [cafeId]).first['value'] as int;
    final metrics = {
      'totalMembers': count(
        'SELECT COUNT(*) AS value FROM memberships WHERE cafe_id=?',
      ),
      'recordedPurchases': count(
        'SELECT COUNT(*) AS value FROM purchases WHERE cafe_id=?',
      ),
      'totalPointsIssued': count(
        "SELECT COALESCE(SUM(delta),0) AS value FROM points WHERE cafe_id=? AND type='earned'",
      ),
      'confirmedRedemptions': count(
        'SELECT COUNT(*) AS value FROM redemptions WHERE cafe_id=?',
      ),
    };
    final recent = database.db.select(
      '''SELECT p.description, p.delta, p.created_at, m.public_member_id
      FROM points p JOIN memberships m ON m.id=p.membership_id AND m.cafe_id=p.cafe_id
      WHERE p.cafe_id=? ORDER BY p.created_at DESC, p.id DESC LIMIT 10''',
      [cafeId],
    );
    return _json(200, {
      'metrics': metrics,
      'recentActivity': [
        for (final row in recent)
          {
            'description': row['description'],
            'delta': row['delta'],
            'memberId': row['public_member_id'],
            'createdAt': row['created_at'],
          },
      ],
    });
  }

  Future<Response> _redemptionPreview(Request request, int cafeId) async {
    final body = await _body(request);
    final token = body['token'];
    if (token is! String || token.trim().isEmpty) {
      throw const ApiException(
        400,
        'VALIDATION_ERROR',
        'A reward token is required.',
      );
    }
    final rows = database.db.select(
      '''SELECT rr.*, r.is_active, r.points_cost AS current_cost,
      m.points_balance, m.public_member_id FROM redemption_requests rr
      JOIN rewards r ON r.id=rr.reward_id AND r.cafe_id=rr.cafe_id
      JOIN memberships m ON m.id=rr.membership_id AND m.cafe_id=rr.cafe_id
      WHERE rr.token_hash=? AND rr.cafe_id=?''',
      [hashSecret(token.replaceFirst('PHERK_REWARD:', '')), cafeId],
    );
    if (rows.isEmpty) {
      throw const ApiException(
        404,
        'REDEMPTION_NOT_FOUND',
        'Reward code not found for this cafe.',
      );
    }
    final row = rows.first;
    if (row['consumed_at'] != null) {
      throw const ApiException(
        409,
        'QR_ALREADY_USED',
        'This reward code was already used.',
      );
    }
    if (DateTime.parse(row['expires_at'] as String).isBefore(_clock())) {
      throw const ApiException(
        410,
        'QR_EXPIRED',
        'This reward code has expired.',
      );
    }
    if (row['is_active'] != 1) {
      throw const ApiException(
        409,
        'REWARD_UNAVAILABLE',
        'This reward is currently paused.',
      );
    }
    if (row['current_cost'] != row['points_cost_snapshot']) {
      throw const ApiException(
        409,
        'REWARD_CHANGED',
        'The reward changed. Request a new code.',
      );
    }
    if ((row['points_balance'] as int) < (row['points_cost_snapshot'] as int)) {
      throw const ApiException(
        409,
        'INSUFFICIENT_POINTS',
        'There are not enough points.',
      );
    }
    return _json(200, {
      'redemption': {
        'rewardName': row['reward_name_snapshot'],
        'pointsCost': row['points_cost_snapshot'],
        'memberId': row['public_member_id'],
        'pointsBalance': row['points_balance'],
        'balanceAfter':
            (row['points_balance'] as int) -
            (row['points_cost_snapshot'] as int),
        'expiresAt': row['expires_at'],
      },
    });
  }

  Map<String, Object?> _validateReward(
    Map<String, Object?> body, {
    required bool partial,
  }) {
    const allowed = {'name', 'description', 'pointsCost', 'isActive'};
    final unknown = body.keys.where((key) => !allowed.contains(key));
    if (unknown.isNotEmpty) {
      throw ApiException(
        400,
        'VALIDATION_ERROR',
        'Unsupported field: ${unknown.first}.',
      );
    }
    final fields = <String, String>{};
    final result = <String, Object?>{};

    if (!partial || body.containsKey('name')) {
      final name = body['name'];
      if (name is! String || name.trim().isEmpty) {
        fields['name'] = 'Name is required.';
      } else if (name.trim().length > 120) {
        fields['name'] = 'Name must be 120 characters or fewer.';
      } else {
        result['name'] = name.trim();
      }
    }
    if (body.containsKey('description')) {
      final description = body['description'];
      if (description != null && description is! String) {
        fields['description'] = 'Description must be text.';
      } else if (description is String && description.trim().length > 500) {
        fields['description'] = 'Description must be 500 characters or fewer.';
      } else {
        final normalized = (description as String?)?.trim();
        result['description'] = normalized == null || normalized.isEmpty
            ? null
            : normalized;
      }
    } else if (!partial) {
      result['description'] = null;
    }
    if (!partial || body.containsKey('pointsCost')) {
      final cost = body['pointsCost'];
      if (cost is! int || cost <= 0) {
        fields['pointsCost'] = 'Points cost must be a positive whole number.';
      } else {
        result['pointsCost'] = cost;
      }
    }
    if (body.containsKey('isActive')) {
      final active = body['isActive'];
      if (active is! bool) {
        fields['isActive'] = 'Status must be true or false.';
      } else {
        result['isActive'] = active;
      }
    }
    if (fields.isNotEmpty) {
      throw ApiException(
        400,
        'VALIDATION_ERROR',
        'Please correct the highlighted fields.',
        fields: fields,
      );
    }
    return result;
  }

  Future<Map<String, Object?>> _body(Request request) async {
    final text = await request.readAsString();
    if (text.trim().isEmpty) return {};
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) throw const FormatException();
    return decoded;
  }

  Map<String, Object?> _rewardJson(Row row) => {
    'id': row['id'],
    'cafeId': row['cafe_id'],
    'name': row['name'],
    'description': row['description'],
    'pointsCost': row['points_cost'],
    'isActive': row['is_active'] == 1,
    'createdAt': row['created_at'],
    'updatedAt': row['updated_at'],
  };

  Response _json(int status, Object value) => Response(
    status,
    body: jsonEncode(value),
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}
