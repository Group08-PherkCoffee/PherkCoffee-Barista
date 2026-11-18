import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pherkcoffee/purchases/data/purchase_repository.dart';
import 'package:pherkcoffee/purchases/domain/purchase.dart';
import 'package:pherkcoffee/purchases/presentation/purchase_entry_form.dart';

void main() {
  const testMember = MemberLookupResult(
    memberId: 'M1028',
    name: 'Demo Customer',
    pointsBalance: 10,
  );

  Widget buildTestWidget({
    required PurchaseRepository repository,
    String? initialMemberCode,
    VoidCallback? onScanCamera,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: PurchaseEntryForm(
            repository: repository,
            cafeId: 1,
            cafeName: 'Bloom & Bean',
            initialMemberCode: initialMemberCode,
            onScanCamera: onScanCamera,
          ),
        ),
      ),
    );
  }

  group('SCRUM-46: PurchaseEntryForm UI & member selection', () {
    testWidgets('displays lookup form and validates empty input', (tester) async {
      final repository = FakePurchaseRepository(members: {'M1028': testMember});
      await tester.pumpWidget(buildTestWidget(repository: repository));

      expect(find.text('Record purchase'), findsOneWidget);
      expect(find.byKey(const Key('purchase-member-input')), findsOneWidget);
      expect(find.byKey(const Key('purchase-lookup-button')), findsOneWidget);

      // Tap lookup without typing member ID
      await tester.tap(find.byKey(const Key('purchase-lookup-button')));
      await tester.pumpAndSettle();

      expect(find.text('Enter a member ID or scan a QR code.'), findsOneWidget);
    });

    testWidgets('shows error when member is not found', (tester) async {
      final repository = FakePurchaseRepository();
      await tester.pumpWidget(buildTestWidget(repository: repository));

      await tester.enterText(
        find.byKey(const Key('purchase-member-input')),
        'UNKNOWN_MEMBER',
      );
      await tester.tap(find.byKey(const Key('purchase-lookup-button')));
      await tester.pumpAndSettle();

      expect(find.text('Member not found for this cafe.'), findsOneWidget);
    });

    testWidgets('selects member by ID and displays member details', (tester) async {
      final repository = FakePurchaseRepository(members: {'M1028': testMember});
      await tester.pumpWidget(buildTestWidget(repository: repository));

      await tester.enterText(
        find.byKey(const Key('purchase-member-input')),
        'M1028',
      );
      await tester.tap(find.byKey(const Key('purchase-lookup-button')));
      await tester.pumpAndSettle();

      // Member details displayed
      expect(find.text('Demo Customer'), findsOneWidget);
      expect(
        find.text('Member ID: M1028 · Balance: 10 pts'),
        findsOneWidget,
      );

      // Amount and receipt fields now visible
      expect(find.byKey(const Key('purchase-amount-input')), findsOneWidget);
      expect(find.byKey(const Key('purchase-receipt-input')), findsOneWidget);
      expect(find.byKey(const Key('purchase-submit-button')), findsOneWidget);
    });

    testWidgets('resolves QR payload prefix (PHERK_MEMBER:M1028)', (tester) async {
      final repository = FakePurchaseRepository(members: {'M1028': testMember});
      await tester.pumpWidget(buildTestWidget(repository: repository));

      await tester.enterText(
        find.byKey(const Key('purchase-member-input')),
        'PHERK_MEMBER:M1028',
      );
      await tester.tap(find.byKey(const Key('purchase-lookup-button')));
      await tester.pumpAndSettle();

      expect(find.text('Demo Customer'), findsOneWidget);
      expect(find.byKey(const Key('purchase-amount-input')), findsOneWidget);
    });

    testWidgets('can change/clear selected member', (tester) async {
      final repository = FakePurchaseRepository(members: {'M1028': testMember});
      await tester.pumpWidget(buildTestWidget(repository: repository));

      await tester.enterText(
        find.byKey(const Key('purchase-member-input')),
        'M1028',
      );
      await tester.tap(find.byKey(const Key('purchase-lookup-button')));
      await tester.pumpAndSettle();

      expect(find.text('Demo Customer'), findsOneWidget);

      // Tap change member
      await tester.tap(find.byKey(const Key('purchase-change-member-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('purchase-member-input')), findsOneWidget);
      expect(find.byKey(const Key('purchase-amount-input')), findsNothing);
    });
  });

  group('SCRUM-46 & SCRUM-47: Purchase validation & submission', () {
    testWidgets('validates amount and receipt inputs', (tester) async {
      final repository = FakePurchaseRepository(members: {'M1028': testMember});
      await tester.pumpWidget(buildTestWidget(repository: repository));

      await tester.enterText(
        find.byKey(const Key('purchase-member-input')),
        'M1028',
      );
      await tester.tap(find.byKey(const Key('purchase-lookup-button')));
      await tester.pumpAndSettle();

      // Submit with empty inputs
      await tester.tap(find.byKey(const Key('purchase-submit-button')));
      await tester.pumpAndSettle();

      expect(
        find.text('Enter a valid purchase amount greater than \$0.'),
        findsOneWidget,
      );
      expect(find.text('Receipt reference is required.'), findsOneWidget);
    });

    testWidgets('records purchase and displays server-calculated award', (tester) async {
      final repository = FakePurchaseRepository(members: {'M1028': testMember});
      await tester.pumpWidget(buildTestWidget(repository: repository));

      // Select member
      await tester.enterText(
        find.byKey(const Key('purchase-member-input')),
        'M1028',
      );
      await tester.tap(find.byKey(const Key('purchase-lookup-button')));
      await tester.pumpAndSettle();

      // Enter amount $24.75 and receipt BB-1048
      await tester.enterText(
        find.byKey(const Key('purchase-amount-input')),
        '24.75',
      );
      await tester.enterText(
        find.byKey(const Key('purchase-receipt-input')),
        'BB-1048',
      );
      await tester.tap(find.byKey(const Key('purchase-submit-button')));
      await tester.pumpAndSettle();

      // Success view displayed with server-calculated award
      expect(find.text('MEMBERSHIP / COMPLETE'), findsOneWidget);
      expect(find.text('24 points added'), findsOneWidget);
      expect(
        find.text('The member now has 34 points at Bloom & Bean.'),
        findsOneWidget,
      );
      expect(find.text('BB-1048'), findsOneWidget);
      expect(find.text(r'$24.75'), findsOneWidget);
      expect(find.text('+24 points'), findsOneWidget);
      expect(find.text('34 points'), findsOneWidget);

      // Tap reset to record another purchase
      await tester.tap(find.byKey(const Key('purchase-reset-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('purchase-member-input')), findsOneWidget);
      expect(find.text('Record purchase'), findsOneWidget);
    });

    testWidgets('displays zero points purchase correctly', (tester) async {
      final repository = FakePurchaseRepository(members: {'M1028': testMember});
      await tester.pumpWidget(buildTestWidget(repository: repository));

      await tester.enterText(
        find.byKey(const Key('purchase-member-input')),
        'M1028',
      );
      await tester.tap(find.byKey(const Key('purchase-lookup-button')));
      await tester.pumpAndSettle();

      // $0.50 with floor rounding earns 0 points
      await tester.enterText(
        find.byKey(const Key('purchase-amount-input')),
        '0.50',
      );
      await tester.enterText(
        find.byKey(const Key('purchase-receipt-input')),
        'BB-ZERO',
      );
      await tester.tap(find.byKey(const Key('purchase-submit-button')));
      await tester.pumpAndSettle();

      expect(find.text('0 points earned'), findsOneWidget);
      expect(find.text('0 points'), findsOneWidget);
      expect(find.text('10 points'), findsOneWidget);
    });
  });

  group('SCRUM-48: Duplicate purchase handling in UI', () {
    testWidgets('shows replay banner on identical retry', (tester) async {
      final repository = FakePurchaseRepository(
        members: {'M1028': testMember},
        initialPurchases: [
          const PurchaseRecord(
            id: 1,
            receiptReference: 'BB-1048',
            amountCents: 2475,
            awardedPoints: 24,
            pointsBalance: 34,
            createdAt: '2026-11-18T08:00:00Z',
          ),
        ],
      );
      await tester.pumpWidget(buildTestWidget(repository: repository));

      await tester.enterText(
        find.byKey(const Key('purchase-member-input')),
        'M1028',
      );
      await tester.tap(find.byKey(const Key('purchase-lookup-button')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('purchase-amount-input')),
        '24.75',
      );
      await tester.enterText(
        find.byKey(const Key('purchase-receipt-input')),
        'BB-1048',
      );
      await tester.tap(find.byKey(const Key('purchase-submit-button')));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Duplicate receipt replayed · No extra points were awarded.',
        ),
        findsOneWidget,
      );
      expect(find.text('24 points added'), findsOneWidget);
    });

    testWidgets('shows conflict error banner when receipt was used with different amount',
        (tester) async {
      final repository = FakePurchaseRepository(
        members: {'M1028': testMember},
        initialPurchases: [
          const PurchaseRecord(
            id: 1,
            receiptReference: 'BB-1048',
            amountCents: 2475,
            awardedPoints: 24,
            pointsBalance: 34,
            createdAt: '2026-11-18T08:00:00Z',
          ),
        ],
      );
      await tester.pumpWidget(buildTestWidget(repository: repository));

      await tester.enterText(
        find.byKey(const Key('purchase-member-input')),
        'M1028',
      );
      await tester.tap(find.byKey(const Key('purchase-lookup-button')));
      await tester.pumpAndSettle();

      // Different amount with same receipt
      await tester.enterText(
        find.byKey(const Key('purchase-amount-input')),
        '50.00',
      );
      await tester.enterText(
        find.byKey(const Key('purchase-receipt-input')),
        'BB-1048',
      );
      await tester.tap(find.byKey(const Key('purchase-submit-button')));
      await tester.pumpAndSettle();

      expect(
        find.text('That receipt was already used for a different purchase.'),
        findsOneWidget,
      );
    });
  });
}
