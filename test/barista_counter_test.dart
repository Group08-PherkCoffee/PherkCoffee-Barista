import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pherkcoffee/app/full_app.dart';
import 'package:pherkcoffee/core/api_client.dart';

void main() {
  testWidgets('an account without a café assignment cannot open the counter', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var revoked = false;
    final api = _api((request) {
      if (request.method == 'DELETE') {
        revoked = true;
        return http.Response('', 204);
      }
      return _session([]);
    });
    await tester.pumpWidget(BaristaApplication(api: api));
    await _signIn(tester);
    expect(find.textContaining('no café staff assignment'), findsOneWidget);
    expect(find.text('Award points'), findsNothing);
    expect(revoked, isTrue);
    expect(api.token, isNull);
  });

  testWidgets(
    'phone counter records cents at the selected café and resets on switch',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = _api((request) {
        final path = request.url.path;
        if (path.endsWith('/sessions')) return _staffSession();
        expect(request.headers['authorization'], 'Bearer staff-session');
        if (path.endsWith('/cafes')) return _cafes();
        if (path.endsWith('/1/members/lookup')) {
          expect(jsonDecode(request.body), {'memberId': 'M1028'});
          return _json({
            'member': {
              'memberId': 'M1028',
              'name': 'Demo Member',
              'pointsBalance': 10,
            },
          });
        }
        if (path.endsWith('/1/purchases')) {
          expect(jsonDecode(request.body), {
            'memberId': 'M1028',
            'amountCents': 2475,
            'receiptReference': 'T-100',
          });
          return _json({
            'replayed': false,
            'purchase': {
              'id': 8,
              'receiptReference': 'T-100',
              'amountCents': 2475,
              'awardedPoints': 24,
              'pointsBalance': 34,
              'createdAt': '2026-11-19T00:00:00Z',
            },
          }, 201);
        }
        throw StateError('Unexpected path $path');
      });
      await tester.pumpWidget(BaristaApplication(api: api));
      await _signIn(tester);
      expect(find.text('Scan membership QR'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('purchase-member-input')),
        'M1028',
      );
      await tester.tap(find.text('Look up member'));
      await tester.pumpAndSettle();
      expect(find.text('Demo Member'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('purchase-amount-input')),
        '24.75',
      );
      await tester.enterText(
        find.byKey(const Key('purchase-receipt-input')),
        'T-100',
      );
      final submit = find.byKey(const Key('purchase-submit-button'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('24 points added'), findsOneWidget);

      final cafePicker = find.byKey(const ValueKey('counter-cafe'));
      await tester.ensureVisible(cafePicker);
      await tester.pumpAndSettle();
      await tester.tap(cafePicker);
      await tester.pumpAndSettle();
      expect(find.text('Unassigned Café'), findsNothing);
      await tester.tap(find.text('Riverstone Café').last);
      await tester.pumpAndSettle();
      expect(find.text('24 points added'), findsNothing);
      expect(find.byKey(const Key('purchase-member-input')), findsOneWidget);
    },
  );

  testWidgets(
    'counter at 599 pixels previews and confirms the exact reward code',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(599, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var confirmations = 0;
      final api = _api((request) {
        final path = request.url.path;
        if (path.endsWith('/sessions')) return _staffSession();
        if (path.endsWith('/cafes')) return _cafes();
        if (path.endsWith('/1/redemption-preview')) {
          expect(jsonDecode(request.body), {
            'token': 'PHERK_REWARD:counter-test',
          });
          return _json({
            'redemption': {
              'rewardName': 'Iced latte',
              'memberId': 'M1028',
              'pointsCost': 20,
              'balanceAfter': 14,
            },
          });
        }
        if (path.endsWith('/1/redemptions')) {
          confirmations++;
          expect(jsonDecode(request.body), {
            'token': 'PHERK_REWARD:counter-test',
          });
          return _json({'redemptionId': 39, 'replayed': true});
        }
        throw StateError('Unexpected path $path');
      });
      await tester.pumpWidget(BaristaApplication(api: api));
      await _signIn(tester);
      await tester.tap(find.text('Redeem'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'PHERK_MEMBER:M1028');
      await tester.tap(find.text('Preview reward'));
      await tester.pumpAndSettle();
      expect(find.textContaining('membership QR'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField),
        'PHERK_REWARD:counter-test',
      );
      await tester.tap(find.text('Preview reward'));
      await tester.pumpAndSettle();
      expect(find.text('Iced latte'), findsOneWidget);
      expect(find.text('14 points'), findsOneWidget);
      expect(confirmations, 0);
      await tester.tap(find.text('Confirm redemption'));
      await tester.pumpAndSettle();
      expect(confirmations, 1);
      expect(find.text('Redemption already recorded'), findsOneWidget);
      expect(find.text('This reward was already claimed.'), findsOneWidget);
      expect(find.text('#39'), findsOneWidget);
    },
  );
  testWidgets(
    'only eligible cafés appear, and widening releases the scanner without signing out',
    (tester) async {
      final binding = tester.binding;
      await binding.setSurfaceSize(const Size(1024, 844));
      addTearDown(() => binding.setSurfaceSize(null));
      var disposed = 0;
      final user = {
        'name': 'Mixed cashier',
        'roles': [
          {'role': 'staff', 'cafeId': 1, 'cafeName': 'Open café'},
          {'role': 'staff', 'cafeId': 2, 'cafeName': 'Preparing café'},
        ],
        'operationalCafeIds': [1],
      };
      final api = _api((request) {
        if (request.url.path.endsWith('/me')) return _json({'user': user});
        return _json({'token': 'fixture-token', 'user': user});
      });
      await tester.pumpWidget(
        BaristaApplication(
          api: api,
          scannerViewBuilder: (
            context, {
            required kind,
            required controller,
            required scanWindow,
            required onDetect,
            required errorBuilder,
            required placeholderBuilder,
          }) => _ScannerLifetime(onDispose: () => disposed++),
        ),
      );
      expect(find.text('Mobile experience only'), findsOneWidget);
      for (final width in [320.0, 390.0, 599.0]) {
        await binding.setSurfaceSize(Size(width, 844));
        await tester.pumpAndSettle();
        expect(find.text('Sign in'), findsOneWidget);
      }
      await _signIn(tester);
      expect(find.text('Open café'), findsWidgets);
      expect(find.text('Preparing café'), findsNothing);
      await tester.tap(find.text('Scan membership QR'));
      await tester.pumpAndSettle();
      expect(find.text('Scanner fixture'), findsOneWidget);
      for (final width in [600.0, 820.0, 1280.0]) {
        await binding.setSurfaceSize(Size(width, 844));
        await tester.pumpAndSettle();
        expect(find.text('Mobile experience only'), findsOneWidget);
      }
      expect(disposed, 1);
      await binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpAndSettle();
      expect(find.text('Open café'), findsWidgets);
      expect(find.text('Sign in'), findsNothing);
      expect(find.text('Scanner fixture'), findsNothing);
      expect(api.token, 'fixture-token');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('staff with only preparation assignments cannot enter counter', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _api((request) {
      if (request.method == 'DELETE') return http.Response('', 204);
      return _json({
        'token': 'fixture-token',
        'user': {
          'name': 'Staff',
          'roles': [
            {'role': 'staff', 'cafeId': 2, 'cafeName': 'Preparation café'},
          ],
          'operationalCafeIds': [],
        },
      });
    });
    await tester.pumpWidget(BaristaApplication(api: api));
    await _signIn(tester);
    expect(
      find.textContaining('temporarily unavailable for counter operations'),
      findsOneWidget,
    );
    expect(find.text('Award points'), findsNothing);
    expect(api.token, isNull);
  });
}

ApiClient _api(http.Response Function(http.Request) handler) => ApiClient(
  Uri.parse('https://test.invalid'),
  httpClient: MockClient((request) async => handler(request)),
);

Future<void> _signIn(WidgetTester tester) async {
  await tester.enterText(find.byType(TextFormField).first, 'staff@demo.test');
  await tester.enterText(find.byType(TextFormField).last, 'Coffee123!');
  await tester.tap(find.text('Sign in'));
  await tester.pumpAndSettle();
}

http.Response _staffSession() => _session([
  {'cafeId': 1, 'role': 'staff'},
  {'cafeId': 2, 'role': 'manager'},
]);

http.Response _session(List<Map<String, Object>> roles) => _json({
  'token': 'staff-session',
  'user': {'name': 'Barista', 'roles': roles},
}, 201);

http.Response _cafes() => _json({
  'cafes': [
    {'id': 1, 'name': 'Bloom & Bean'},
    {'id': 2, 'name': 'Riverstone Café'},
    {'id': 3, 'name': 'Unassigned Café'},
  ],
});

http.Response _json(Object value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

class _ScannerLifetime extends StatefulWidget {
  const _ScannerLifetime({required this.onDispose});
  final VoidCallback onDispose;

  @override
  State<_ScannerLifetime> createState() => _ScannerLifetimeState();
}

class _ScannerLifetimeState extends State<_ScannerLifetime> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Text('Scanner fixture');
}
