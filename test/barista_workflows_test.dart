import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:pherkcoffee/app/full_app.dart';
import 'package:pherkcoffee/app/design.dart';
import 'package:pherkcoffee/core/api_client.dart';
import 'package:pherkcoffee/purchases/data/purchase_repository.dart';
import 'package:pherkcoffee/purchases/domain/purchase.dart';
import 'package:pherkcoffee/purchases/presentation/purchase_controller.dart';

void main() {
  group('Staff authentication & café context', () {
    testWidgets(
      'uses cafeName from session roles directly without calling /cafes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var cafesCalled = false;
        final api = _api((request) {
          final path = request.url.path;
          if (path.endsWith('/sessions')) {
            return _json({
              'token': 'staff-token',
              'user': {
                'name': 'Alex Staff',
                'roles': [
                  {'cafeId': 1, 'role': 'staff', 'cafeName': 'Bloom & Bean'},
                  {
                    'cafeId': 2,
                    'role': 'manager',
                    'cafeName': 'Riverstone Cafe',
                  },
                ],
              },
            }, 201);
          }
          if (path.endsWith('/cafes')) {
            cafesCalled = true;
            return _json({'cafes': []});
          }
          throw StateError('Unexpected path $path');
        });

        await tester.pumpWidget(BaristaApplication(api: api));
        await _signIn(tester);

        expect(cafesCalled, isFalse);
        expect(find.text('Bloom & Bean'), findsWidgets);
        expect(find.byKey(const Key('counter-active-cafe-banner')), findsOne);
      },
    );

    testWidgets(
      'invalid login credentials show error without triggering session-expired notice',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final api = _api((request) {
          return _json({
            'error': {
              'code': 'INVALID_CREDENTIALS',
              'message': 'Email or password is incorrect.',
            },
          }, 401);
        });

        await tester.pumpWidget(BaristaApplication(api: api));
        await _signIn(tester);

        expect(find.text('Email or password is incorrect.'), findsOneWidget);
        expect(find.byKey(const Key('sign-in-notice')), findsNothing);
      },
    );

    testWidgets(
      'sign-out revokes session; unreachable server still clears local state with notice',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var deleteCount = 0;
        var failDelete = false;
        final api = _api((request) {
          if (request.method == 'POST' &&
              request.url.path.endsWith('/sessions')) {
            return _sessionWithNames();
          }
          if (request.method == 'DELETE' &&
              request.url.path.endsWith('/sessions/current')) {
            deleteCount++;
            if (failDelete) {
              throw http.ClientException('offline');
            }
            return http.Response('', 204);
          }
          throw StateError('Unexpected ${request.method} ${request.url.path}');
        });

        await tester.pumpWidget(BaristaApplication(api: api));
        await _signIn(tester);
        expect(api.token, 'staff-session');

        await tester.tap(find.widgetWithText(NavigationDestination, 'Account'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(OutlinedButton, 'Sign out'));
        await tester.pumpAndSettle();
        expect(deleteCount, 1);
        expect(api.token, isNull);
        expect(find.text('Staff sign-in'), findsOneWidget);
        expect(find.byKey(const Key('sign-in-notice')), findsNothing);

        // Sign in again and fail server revocation on sign-out.
        failDelete = true;
        await _signIn(tester);
        expect(api.token, 'staff-session');
        await tester.tap(find.widgetWithText(NavigationDestination, 'Account'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(OutlinedButton, 'Sign out'));
        await tester.pumpAndSettle();

        expect(deleteCount, 2);
        expect(api.token, isNull);
        expect(find.text('Staff sign-in'), findsOneWidget);
        expect(find.byKey(const Key('sign-in-notice')), findsOneWidget);
        expect(
          find.textContaining('Signed out on this device'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'protected 401 expires session, pops open scanner route, and shows notice',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final api = _api((request) {
          if (request.url.path.endsWith('/sessions')) {
            return _sessionWithNames();
          }
          if (request.url.path.endsWith('/members/lookup')) {
            return _json({
              'error': {
                'code': 'UNAUTHENTICATED',
                'message': 'The session is invalid or expired.',
              },
            }, 401);
          }
          throw StateError('Unexpected ${request.url.path}');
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
            }) => const SizedBox(key: Key('fake-scanner-canvas')),
          ),
        );
        await _signIn(tester);

        // Open scanner route on top of counter, then pop back and trigger 401.
        await tester.tap(find.byKey(const Key('purchase-camera-button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('fake-scanner-canvas')), findsOneWidget);

        await tester.tap(find.byKey(const Key('scanner-manual-entry-button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('purchase-member-input')),
          'M1028',
        );
        await tester.tap(find.byKey(const Key('purchase-lookup-button')));
        await tester.pumpAndSettle();

        expect(api.token, isNull);
        expect(find.text('Staff sign-in'), findsOneWidget);
        expect(find.byKey(const Key('sign-in-notice')), findsOneWidget);
        expect(find.text('Your session expired. Sign in again.'), findsOne);
      },
    );

    testWidgets('late 401 from superseded session does not clear newer token', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final firstLookupCompleter = Completer<http.Response>();
      var expiredCalls = 0;
      final api = ApiClient(
        Uri.parse('https://test.invalid'),
        token: 'old-token',
        httpClient: MockClient((request) async {
          if (request.headers['authorization'] == 'Bearer old-token') {
            return firstLookupCompleter.future;
          }
          return _json({'ok': true});
        }),
      );
      api.onSessionExpired = () => expiredCalls++;

      final oldCall = expectLater(
        api.post('/api/v1/cafes/1/members/lookup', {'memberId': 'M1028'}),
        throwsA(isA<ApiError>()),
      );

      // Switch active token before the old call finishes with 401.
      api.token = 'new-token';
      firstLookupCompleter.complete(
        _json({
          'error': {'code': 'UNAUTHENTICATED', 'message': 'Expired'},
        }, 401),
      );
      await oldCall;

      expect(api.token, 'new-token');
      expect(expiredCalls, 0);
    });

    testWidgets('single-cafe staff has disabled cafe picker', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = _api((request) {
        if (request.url.path.endsWith('/sessions')) {
          return _json({
            'token': 'staff-session',
            'user': {
              'name': 'Solo Staff',
              'roles': [
                {'cafeId': 1, 'role': 'staff', 'cafeName': 'Bloom & Bean'},
              ],
            },
          }, 201);
        }
        throw StateError('Unexpected ${request.url.path}');
      });

      await tester.pumpWidget(BaristaApplication(api: api));
      await _signIn(tester);

      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      final picker = tester.widget<PherkDropdown<int>>(
        find.byKey(const ValueKey('counter-cafe')),
      );
      expect(picker.onChanged, isNull);
    });
  });

  group('Membership identification & async safety', () {
    test('PurchaseController rejects reward QR, malformed inputs, clears prior member on failure, and ignores stale responses', () async {
      final firstCompleter = Completer<MemberLookupResult>();
      var callCount = 0;
      final repo = FakePurchaseRepository(
        onLookup: (cafeId, query) {
          callCount++;
          if (callCount == 1) return firstCompleter.future;
          return Future.value(
            const MemberLookupResult(
              memberId: 'M1028',
              name: 'Demo Customer',
              pointsBalance: 15,
            ),
          );
        },
      );
      final controller = PurchaseController(repository: repo, cafeId: 1);

      // Pre-select a member, then fail with empty input -> selectedMember cleared.
      controller.selectMember(
        const MemberLookupResult(
          memberId: 'M9999',
          name: 'Previous',
          pointsBalance: 5,
        ),
      );
      expect(await controller.lookupMember('   '), isFalse);
      expect(controller.selectedMember, isNull);
      expect(controller.errorMessage, isNotNull);

      // Reject reward QR.
      expect(await controller.lookupMember('PHERK_REWARD:abc123'), isFalse);
      expect(controller.errorCode, 'WRONG_QR_TYPE');
      expect(controller.errorMessage, contains('reward QR'));

      // Reject malformed QR / ID inputs.
      for (final bad in [
        'PHERK_MEMBER:',
        'PHERK_MEMBER:bad:id',
        'M 1028',
        'M${'A' * 49}',
      ]) {
        expect(await controller.lookupMember(bad), isFalse);
        expect(controller.errorCode, 'VALIDATION_ERROR');
      }

      // Start async lookup, then resetForm() before it completes -> stale response ignored.
      final pending = controller.lookupMember('M1028');
      expect(controller.isLoading, isTrue);
      controller.resetForm();
      expect(controller.isLoading, isFalse);

      firstCompleter.complete(
        const MemberLookupResult(
          memberId: 'M-STALE',
          name: 'Stale Member',
          pointsBalance: 99,
        ),
      );
      expect(await pending, isFalse);
      expect(controller.selectedMember, isNull);

      // Next lookup succeeds cleanly.
      expect(await controller.lookupMember('M1028'), isTrue);
      expect(controller.selectedMember?.memberId, 'M1028');
    });

    testWidgets(
      'failed lookup clears previous member and handles 403 deactivated staff',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var activeStaff = true;
        final api = _api((request) {
          final path = request.url.path;
          if (path.endsWith('/sessions')) return _sessionWithNames();
          if (path.endsWith('/1/members/lookup')) {
            if (!activeStaff) {
              return _json({
                'error': {
                  'code': 'FORBIDDEN',
                  'message': 'You do not have permission for this café.',
                },
              }, 403);
            }
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            if (body['memberId'] == 'M1028') {
              return _json({
                'member': {
                  'memberId': 'M1028',
                  'name': 'Demo Member',
                  'pointsBalance': 10,
                },
              });
            }
            return _json({
              'error': {
                'code': 'MEMBER_NOT_FOUND',
                'message': 'Member not found for this cafe.',
              },
            }, 404);
          }
          throw StateError('Unexpected $path');
        });

        await tester.pumpWidget(BaristaApplication(api: api));
        await _signIn(tester);

        await tester.enterText(
          find.byKey(const Key('purchase-member-input')),
          'M1028',
        );
        await tester.tap(find.byKey(const Key('purchase-lookup-button')));
        await tester.pumpAndSettle();
        expect(find.text('Demo Member'), findsOneWidget);

        // Change member and attempt lookup while deactivated -> 403 error, no member shown.
        activeStaff = false;
        await tester.tap(
          find.byKey(const Key('purchase-change-member-button')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('purchase-member-input')),
          'M1028',
        );
        await tester.tap(find.byKey(const Key('purchase-lookup-button')));
        await tester.pumpAndSettle();

        expect(find.text('Demo Member'), findsNothing);
        expect(
          find.text('You do not have permission for this café.'),
          findsOneWidget,
        );
      },
    );
  });

  group('QR scanning & camera behavior', () {
    test('parseBaristaCode enforces member vs reward prefixes and format', () {
      expect(
        parseBaristaCode('PHERK_MEMBER:M1028', BaristaCodeKind.member).value,
        'PHERK_MEMBER:M1028',
      );
      expect(
        parseBaristaCode('PHERK_REWARD:tok123', BaristaCodeKind.reward).value,
        'PHERK_REWARD:tok123',
      );
      expect(
        parseBaristaCode('PHERK_REWARD:tok123', BaristaCodeKind.member).error,
        contains('reward QR'),
      );
      expect(
        parseBaristaCode('PHERK_MEMBER:M1028', BaristaCodeKind.reward).error,
        contains('membership QR'),
      );
      expect(
        parseBaristaCode('PHERK_MEMBER:', BaristaCodeKind.member).value,
        isNull,
      );
      expect(
        parseBaristaCode('PHERK_REWARD:', BaristaCodeKind.reward).value,
        isNull,
      );
      expect(
        parseBaristaCode('https://example.com', BaristaCodeKind.member).value,
        isNull,
      );
    });

    testWidgets(
      'membership scanner rejects reward QR, ignores duplicate detections, and triggers lookup once',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        void Function(BarcodeCapture)? capturedDetect;
        var lookupCalls = 0;

        final api = _api((request) {
          final path = request.url.path;
          if (path.endsWith('/sessions')) return _sessionWithNames();
          if (path.endsWith('/1/members/lookup')) {
            lookupCalls++;
            expect(jsonDecode(request.body), {
              'qrPayload': 'PHERK_MEMBER:M1028',
            });
            return _json({
              'member': {
                'memberId': 'M1028',
                'name': 'Scanned Member',
                'pointsBalance': 42,
              },
            });
          }
          throw StateError('Unexpected $path');
        });

        await tester.pumpWidget(
          BaristaApplication(
            api: api,
            scannerViewBuilder:
                (
                  context, {
                  required kind,
                  required controller,
                  required scanWindow,
                  required onDetect,
                  required errorBuilder,
                  required placeholderBuilder,
                }) {
                  capturedDetect = onDetect;
                  return const SizedBox(key: Key('scanner-canvas'));
                },
          ),
        );
        await _signIn(tester);

        await tester.tap(find.byKey(const Key('purchase-camera-button')));
        await tester.pumpAndSettle();
        expect(find.text('Scan membership QR'), findsWidgets);

        // Wrong QR type keeps scanner open with clear feedback.
        capturedDetect!(
          const BarcodeCapture(
            barcodes: [Barcode(rawValue: 'PHERK_REWARD:tok123')],
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('scanner-canvas')), findsOneWidget);
        expect(
          find.text(
            'That is a reward QR. Ask the customer for their membership QR.',
          ),
          findsOneWidget,
        );

        // Valid QR followed immediately by duplicate callback pops once and looks up once.
        capturedDetect!(
          const BarcodeCapture(
            barcodes: [Barcode(rawValue: 'PHERK_MEMBER:M1028')],
          ),
        );
        capturedDetect!(
          const BarcodeCapture(
            barcodes: [Barcode(rawValue: 'PHERK_MEMBER:M1028')],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('scanner-canvas')), findsNothing);
        expect(lookupCalls, 1);
        expect(find.text('Scanned Member'), findsOneWidget);
      },
    );

    testWidgets(
      'reward scanner rejects membership QR, handles permission/unsupported errors, and pops reward token',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        void Function(BarcodeCapture)? capturedDetect;
        Widget Function(BuildContext, MobileScannerException)? capturedError;

        final api = _api((request) {
          final path = request.url.path;
          if (path.endsWith('/sessions')) return _sessionWithNames();
          if (path.endsWith('/1/redemption-preview')) {
            expect(jsonDecode(request.body), {
              'token': 'PHERK_REWARD:tok-scan-1',
            });
            return _json({
              'redemption': {
                'rewardName': 'Free iced latte',
                'memberId': 'M1028',
                'pointsCost': 20,
                'pointsBalance': 42,
                'balanceAfter': 22,
              },
            });
          }
          throw StateError('Unexpected $path');
        });

        MobileScannerException? simulatedError;

        await tester.pumpWidget(
          BaristaApplication(
            api: api,
            scannerViewBuilder:
                (
                  context, {
                  required kind,
                  required controller,
                  required scanWindow,
                  required onDetect,
                  required errorBuilder,
                  required placeholderBuilder,
                }) {
                  capturedDetect = onDetect;
                  capturedError = errorBuilder;
                  final currentError = simulatedError;
                  if (currentError != null) {
                    return errorBuilder(context, currentError);
                  }
                  return const SizedBox(key: Key('reward-scanner-canvas'));
                },
          ),
        );
        await _signIn(tester);
        await tester.tap(find.text('Redeem'));
        await tester.pumpAndSettle();

        // Permission denied view + manual fallback.
        simulatedError = const MobileScannerException(
          errorCode: MobileScannerErrorCode.permissionDenied,
        );
        await tester.tap(find.byKey(const Key('redemption-scan-button')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Camera access was denied'), findsOneWidget);
        expect(find.byKey(const Key('scanner-retry-button')), findsOneWidget);
        await tester.tap(find.byKey(const Key('scanner-manual-entry-button')));
        await tester.pumpAndSettle();

        // Unsupported camera view.
        simulatedError = const MobileScannerException(
          errorCode: MobileScannerErrorCode.unsupported,
        );
        await tester.tap(find.byKey(const Key('redemption-scan-button')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Camera scanning is not supported'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('scanner-retry-button')), findsNothing);
        await tester.tap(find.byKey(const Key('scanner-manual-entry-button')));
        await tester.pumpAndSettle();

        // Live scan: reject membership QR, accept reward QR.
        simulatedError = null;
        await tester.tap(find.byKey(const Key('redemption-scan-button')));
        await tester.pumpAndSettle();
        expect(capturedError, isNotNull);

        capturedDetect!(
          const BarcodeCapture(
            barcodes: [Barcode(rawValue: 'PHERK_MEMBER:M1028')],
          ),
        );
        await tester.pump();
        expect(
          find.text(
            'That is a membership QR. Ask the customer for their reward QR.',
          ),
          findsOneWidget,
        );

        capturedDetect!(
          const BarcodeCapture(
            barcodes: [Barcode(rawValue: 'PHERK_REWARD:tok-scan-1')],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Free iced latte'), findsOneWidget);
        expect(find.text('42 points'), findsOneWidget);
        expect(find.text('22 points'), findsOneWidget);
      },
    );
  });

  group('Purchase review, safe retry & error handling', () {
    testWidgets(
      'shows inline transaction review and supports safe retry with same receipt after timeout',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var purchaseAttempts = 0;
        final recordedReceipts = <String>[];

        final api = _api((request) {
          final path = request.url.path;
          if (path.endsWith('/sessions')) return _sessionWithNames();
          if (path.endsWith('/1/members/lookup')) {
            return _json({
              'member': {
                'memberId': 'M1028',
                'name': 'Demo Member',
                'pointsBalance': 10,
              },
            });
          }
          if (path.endsWith('/1/purchases')) {
            purchaseAttempts++;
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            recordedReceipts.add(body['receiptReference'] as String);
            if (purchaseAttempts == 1) {
              throw TimeoutException('timed out');
            }
            return _json({
              'replayed': true,
              'purchase': {
                'id': 88,
                'receiptReference': body['receiptReference'],
                'amountCents': 1250,
                'awardedPoints': 12,
                'pointsBalance': 22,
                'createdAt': '2026-11-29T00:00:00Z',
              },
            }, 200);
          }
          throw StateError('Unexpected $path');
        });

        await tester.pumpWidget(BaristaApplication(api: api));
        await _signIn(tester);

        await tester.enterText(
          find.byKey(const Key('purchase-member-input')),
          'M1028',
        );
        await tester.tap(find.byKey(const Key('purchase-lookup-button')));
        await tester.pumpAndSettle();

        // Invalid decimal precision & long receipt rejected.
        await tester.enterText(
          find.byKey(const Key('purchase-amount-input')),
          '12.345',
        );
        await tester.enterText(
          find.byKey(const Key('purchase-receipt-input')),
          'R' * 81,
        );
        expect(find.byKey(const Key('purchase-review-summary')), findsNothing);
        final submit = find.byKey(const Key('purchase-submit-button'));
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(
          find.text('Enter a valid purchase amount greater than \$0.'),
          findsOneWidget,
        );
        expect(
          find.text('Receipt reference must be 80 characters or fewer.'),
          findsOneWidget,
        );

        // Valid inputs show inline review box.
        await tester.enterText(
          find.byKey(const Key('purchase-amount-input')),
          '12.50',
        );
        await tester.enterText(
          find.byKey(const Key('purchase-receipt-input')),
          'REC-TIMEOUT-1',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('purchase-review-summary')),
          findsOneWidget,
        );
        expect(find.text('Review transaction'), findsOneWidget);
        expect(find.text(r'$12.50'), findsOneWidget);
        expect(
          find.text('Points will be calculated by the server when recorded.'),
          findsOneWidget,
        );

        // First attempt times out; member and receipt are preserved for safe retry.
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('purchase-retry-hint')), findsOneWidget);
        expect(find.text('Retry award points'), findsOneWidget);
        expect(find.text('Demo Member'), findsOneWidget);

        // Retry submits the exact same receipt reference and displays replay confirmation.
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(purchaseAttempts, 2);
        expect(recordedReceipts, ['REC-TIMEOUT-1', 'REC-TIMEOUT-1']);
        expect(find.text('Receipt already recorded'), findsOneWidget);
        expect(
          find.text(
            'Duplicate receipt replayed · No extra points were awarded.',
          ),
          findsOneWidget,
        );
        expect(find.text('Original points earned'), findsOneWidget);
      },
    );
  });

  group('Reward redemption preview, errors & safe confirmation retry', () {
    testWidgets(
      'handles preview errors, cancel, network retry preserving token, and already-claimed replay warning',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var nextPreviewError = <String, dynamic>{};
        var nextPreviewStatus = 200;
        var confirmAttempts = 0;

        final api = _api((request) {
          final path = request.url.path;
          if (path.endsWith('/sessions')) return _sessionWithNames();
          if (path.endsWith('/1/redemption-preview')) {
            if (nextPreviewStatus != 200) {
              return _json(nextPreviewError, nextPreviewStatus);
            }
            return _json({
              'redemption': {
                'rewardName': 'Free iced latte',
                'memberId': 'M1028',
                'pointsCost': 20,
                'pointsBalance': 25,
                'balanceAfter': 5,
              },
            });
          }
          if (path.endsWith('/1/redemptions')) {
            confirmAttempts++;
            if (confirmAttempts == 1) {
              throw http.ClientException('connection dropped');
            }
            if (confirmAttempts == 2) {
              return _json({'redemptionId': 77, 'pointsSpent': 20}, 201);
            }
            return _json({'redemptionId': 77, 'replayed': true}, 200);
          }
          throw StateError('Unexpected $path');
        });

        await tester.pumpWidget(BaristaApplication(api: api));
        await _signIn(tester);
        await tester.tap(find.text('Redeem'));
        await tester.pumpAndSettle();

        // Empty and malformed inputs.
        await tester.tap(find.byKey(const Key('redemption-preview-button')));
        await tester.pumpAndSettle();
        expect(
          find.text('Enter the reward code or scan its QR.'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('redemption-code-input')),
          'PHERK_REWARD:bad:tok',
        );
        await tester.tap(find.byKey(const Key('redemption-preview-button')));
        await tester.pumpAndSettle();
        expect(
          find.text('Enter a valid reward code or scan its QR.'),
          findsOneWidget,
        );

        // Backend error cases on preview: expired, already used, paused, repriced, insufficient, 403.
        for (final entry in [
          (410, 'QR_EXPIRED', 'This reward code has expired.'),
          (409, 'QR_ALREADY_USED', 'This reward code was already used.'),
          (409, 'REWARD_UNAVAILABLE', 'This reward is currently paused.'),
          (409, 'REWARD_CHANGED', 'The reward changed. Request a new code.'),
          (409, 'INSUFFICIENT_POINTS', 'There are not enough points.'),
          (404, 'REDEMPTION_NOT_FOUND', 'Reward code not found for this cafe.'),
          (403, 'FORBIDDEN', 'You do not have permission for this café.'),
        ]) {
          nextPreviewStatus = entry.$1;
          nextPreviewError = {
            'error': {'code': entry.$2, 'message': entry.$3},
          };
          await tester.enterText(
            find.byKey(const Key('redemption-code-input')),
            'PHERK_REWARD:tok-test',
          );
          await tester.tap(find.byKey(const Key('redemption-preview-button')));
          await tester.pumpAndSettle();
          expect(find.text(entry.$3), findsOneWidget);
        }

        // Valid preview -> cancel does not confirm.
        nextPreviewStatus = 200;
        await tester.enterText(
          find.byKey(const Key('redemption-code-input')),
          'PHERK_REWARD:tok-live',
        );
        await tester.tap(find.byKey(const Key('redemption-preview-button')));
        await tester.pumpAndSettle();
        expect(find.text('Free iced latte'), findsOneWidget);
        expect(find.text('25 points'), findsOneWidget);
        expect(find.text('5 points'), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const Key('redemption-cancel-button')),
        );
        await tester.tap(find.byKey(const Key('redemption-cancel-button')));
        await tester.pumpAndSettle();
        expect(confirmAttempts, 0);

        // Valid preview -> network failure on confirm keeps review context for safe retry.
        await tester.enterText(
          find.byKey(const Key('redemption-code-input')),
          'PHERK_REWARD:tok-live',
        );
        await tester.tap(find.byKey(const Key('redemption-preview-button')));
        await tester.pumpAndSettle();
        final confirmBtn = find.byKey(const Key('redemption-confirm-button'));
        await tester.ensureVisible(confirmBtn);
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('redemption-retry-hint')), findsOneWidget);
        expect(find.text('Retry confirmation'), findsOneWidget);
        expect(find.text('Free iced latte'), findsOneWidget);

        // Retry succeeds (201 fresh).
        await tester.ensureVisible(confirmBtn);
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();
        expect(find.text('Reward redeemed'), findsOneWidget);
        expect(find.text('20 points deducted.'), findsOneWidget);
        expect(find.text('#77'), findsOneWidget);

        // Replay confirmation on another attempt displays explicit warning.
        await tester.ensureVisible(
          find.byKey(const Key('redemption-reset-button')),
        );
        await tester.tap(find.byKey(const Key('redemption-reset-button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('redemption-code-input')),
          'PHERK_REWARD:tok-live',
        );
        await tester.tap(find.byKey(const Key('redemption-preview-button')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(confirmBtn);
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();
        expect(find.text('Redemption already recorded'), findsOneWidget);
        expect(find.text('This reward was already claimed.'), findsOneWidget);
        expect(find.text('Do not hand out another reward.'), findsOneWidget);
        expect(find.byIcon(Icons.info_outline), findsOneWidget);
      },
    );

    testWidgets(
      'stale async redemption preview response is discarded after café switch',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final previewCompleter = Completer<http.Response>();
        final api = _api((request) {
          final path = request.url.path;
          if (path.endsWith('/sessions')) {
            final session =
                jsonDecode(_sessionWithNames().body) as Map<String, dynamic>;
            session['user']['operationalCafeIds'] = [1, 2];
            return _json(session, 201);
          }
          if (path.endsWith('/me')) {
            return _json({
              'user': {
                'name': 'Demo Staff',
                'roles': [
                  {'cafeId': 2, 'role': 'staff', 'cafeName': 'Riverstone Cafe'},
                ],
                'operationalCafeIds': [2],
              },
            });
          }
          if (path.endsWith('/1/redemption-preview')) {
            return previewCompleter.future;
          }
          throw StateError('Unexpected $path');
        });

        await tester.pumpWidget(BaristaApplication(api: api));
        await _signIn(tester);
        await tester.tap(find.text('Redeem'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('redemption-code-input')),
          'PHERK_REWARD:slow-tok',
        );
        await tester.tap(find.byKey(const Key('redemption-preview-button')));
        await tester.pump();

        // User navigation stays locked until the pending transaction finishes.
        final picker = find.byKey(const ValueKey('counter-cafe'));
        expect(tester.widget<PherkDropdown<int>>(picker).onChanged, isNull);

        // Authoritative context can still change on app resume.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        await tester.pump();

        expect(find.text('Riverstone Cafe'), findsOneWidget);

        // Complete late preview for cafe 1 -> must NOT appear under cafe 2.
        previewCompleter.complete(
          _json({
            'redemption': {
              'rewardName': 'Stale Latte',
              'memberId': 'M1028',
              'pointsCost': 20,
              'balanceAfter': 5,
            },
          }),
        );
        await tester.pumpAndSettle();
        expect(find.text('Stale Latte'), findsNothing);
      },
    );
  });

  group('Narrow-screen layout checks (320x568 with keyboard inset)', () {
    testWidgets(
      'sign-in, earn, redeem, and scanner render without overflow on 320x568',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 568));
        tester.view.viewInsets = const FakeViewPadding(bottom: 245);
        addTearDown(() {
          tester.view.resetViewInsets();
          tester.binding.setSurfaceSize(null);
        });

        final api = _api((request) {
          final path = request.url.path;
          if (path.endsWith('/sessions')) return _sessionWithNames();
          if (path.endsWith('/1/members/lookup')) {
            return _json({
              'member': {
                'memberId': 'M1028',
                'name': 'Very Long Customer Display Name',
                'pointsBalance': 10,
              },
            });
          }
          if (path.endsWith('/1/purchases')) {
            return _json({
              'replayed': false,
              'purchase': {
                'id': 1,
                'receiptReference': 'R-320',
                'amountCents': 500,
                'awardedPoints': 5,
                'pointsBalance': 15,
                'createdAt': '2026-11-29T00:00:00Z',
              },
            }, 201);
          }
          if (path.endsWith('/1/redemption-preview')) {
            return _json({
              'redemption': {
                'rewardName': 'Espresso Tonic Special',
                'memberId': 'M1028',
                'pointsCost': 10,
                'pointsBalance': 15,
                'balanceAfter': 5,
              },
            });
          }
          if (path.endsWith('/1/redemptions')) {
            return _json({'redemptionId': 12, 'pointsSpent': 10}, 201);
          }
          throw StateError('Unexpected $path');
        });

        await tester.pumpWidget(
          BaristaApplication(
            api: api,
            scannerViewBuilder:
                (
                  context, {
                  required kind,
                  required controller,
                  required scanWindow,
                  required onDetect,
                  required errorBuilder,
                  required placeholderBuilder,
                }) => errorBuilder(
                  context,
                  const MobileScannerException(
                    errorCode: MobileScannerErrorCode.permissionDenied,
                  ),
                ),
          ),
        );
        expect(tester.takeException(), isNull);

        await _signIn(tester);
        expect(tester.takeException(), isNull);

        // Open scanner error screen at 320x568 with keyboard inset.
        final camBtn = find.byKey(const Key('purchase-camera-button'));
        await tester.ensureVisible(camBtn);
        await tester.tap(camBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const Key('scanner-manual-entry-button')));
        await tester.pumpAndSettle();

        // Lookup -> Purchase + Review -> Success.
        final memberInput = find.byKey(const Key('purchase-member-input'));
        await tester.ensureVisible(memberInput);
        await tester.enterText(memberInput, 'M1028');
        final lookupBtn = find.byKey(const Key('purchase-lookup-button'));
        await tester.ensureVisible(lookupBtn);
        await tester.tap(lookupBtn);
        await tester.pumpAndSettle();
        final amountInput = find.byKey(const Key('purchase-amount-input'));
        await tester.ensureVisible(amountInput);
        await tester.enterText(amountInput, '5.00');
        final receiptInput = find.byKey(const Key('purchase-receipt-input'));
        await tester.ensureVisible(receiptInput);
        await tester.enterText(receiptInput, 'R-320');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final submit = find.byKey(const Key('purchase-submit-button'));
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Switch to Redeem reward -> Preview -> Confirm.
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        final redeemTab = find.text('Redeem');
        await tester.ensureVisible(redeemTab);
        await tester.tap(redeemTab);
        await tester.pumpAndSettle();
        tester.view.viewInsets = const FakeViewPadding(bottom: 245);
        await tester.pumpAndSettle();
        final codeInput = find.byKey(const Key('redemption-code-input'));
        await tester.ensureVisible(codeInput);
        await tester.enterText(codeInput, 'PHERK_REWARD:tok-320');
        final previewBtn = find.byKey(const Key('redemption-preview-button'));
        await tester.ensureVisible(previewBtn);
        await tester.tap(previewBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final confirm = find.byKey(const Key('redemption-confirm-button'));
        await tester.ensureVisible(confirm);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}

ApiClient _api(FutureOr<http.Response> Function(http.Request) handler) =>
    ApiClient(
      Uri.parse('https://test.invalid'),
      httpClient: MockClient((request) async => await handler(request)),
    );

Future<void> _signIn(WidgetTester tester) async {
  await tester.enterText(find.byType(TextFormField).first, 'staff@demo.test');
  await tester.enterText(find.byType(TextFormField).last, 'Coffee123!');
  await tester.ensureVisible(find.text('Sign in'));
  await tester.tap(find.text('Sign in'));
  await tester.pumpAndSettle();
}

http.Response _sessionWithNames() => _json({
  'token': 'staff-session',
  'user': {
    'name': 'Barista',
    'roles': [
      {'cafeId': 1, 'role': 'staff', 'cafeName': 'Bloom & Bean'},
      {'cafeId': 2, 'role': 'manager', 'cafeName': 'Riverstone Cafe'},
    ],
  },
}, 201);

http.Response _json(Object value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
