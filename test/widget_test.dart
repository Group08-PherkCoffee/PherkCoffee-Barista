import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pherkcoffee/rewards/presentation/manage_rewards_page.dart';
import 'package:pherkcoffee/rewards/data/reward_repository.dart';
import 'package:pherkcoffee/rewards/domain/reward.dart';

void main() {
  testWidgets('shows loading then reward success state', (tester) async {
    final completer = Completer<List<Reward>>();
    final repository = FakeRewardRepository(onLoad: () => completer.future);
    await tester.pumpWidget(testApp(repository));
    expect(find.byKey(const Key('rewards-loading')), findsOneWidget);

    completer.complete([reward]);
    await tester.pumpAndSettle();
    expect(find.text('Free iced latte'), findsOneWidget);
    expect(find.text('30 points'), findsOneWidget);
    expect(find.text('ACTIVE'), findsOneWidget);
  });

  testWidgets('shows empty state', (tester) async {
    await tester.pumpWidget(testApp(FakeRewardRepository()));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rewards-empty')), findsOneWidget);
    expect(find.text('No rewards yet'), findsOneWidget);
  });

  testWidgets('shows an error and can retry', (tester) async {
    var calls = 0;
    final repository = FakeRewardRepository(onLoad: () {
      calls++;
      if (calls == 1) throw const RewardApiException('Network unavailable.');
      return Future.value([reward]);
    });
    await tester.pumpWidget(testApp(repository));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rewards-error')), findsOneWidget);
    expect(find.text('Network unavailable.'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Free iced latte'), findsOneWidget);
  });

  testWidgets('creates a reward and validates required fields', (tester) async {
    final repository = FakeRewardRepository();
    await tester.pumpWidget(testApp(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('create-reward-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-reward-button')));
    await tester.pump();
    expect(find.text('Name is required.'), findsOneWidget);
    expect(find.text('Enter a positive whole number.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('reward-name-field')), 'Free cookie');
    await tester.enterText(find.byKey(const Key('reward-cost-field')), '20');
    await tester.tap(find.byKey(const Key('save-reward-button')));
    await tester.pumpAndSettle();
    expect(find.text('Free cookie'), findsOneWidget);
    expect(repository.created, hasLength(1));
  });

  testWidgets('pauses and resumes a reward', (tester) async {
    final repository = FakeRewardRepository(initial: [reward]);
    await tester.pumpWidget(testApp(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('toggle-1')));
    await tester.pumpAndSettle();
    expect(find.text('PAUSED'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);

    await tester.tap(find.byKey(const Key('toggle-1')));
    await tester.pumpAndSettle();
    expect(find.text('ACTIVE'), findsOneWidget);
    expect(repository.updates, hasLength(2));
  });
}

const reward = Reward(
  id: 1,
  cafeId: 1,
  name: 'Free iced latte',
  description: 'Any regular iced latte',
  pointsCost: 30,
  isActive: true,
);

Widget testApp(RewardRepository repository) => MaterialApp(
      home: ManageRewardsPage(repository: repository, cafeId: 1, cafeName: 'Bloom & Bean'),
    );

class FakeRewardRepository implements RewardRepository {
  FakeRewardRepository({List<Reward>? initial, this.onLoad})
      : rewards = [...?initial];

  List<Reward> rewards;
  final Future<List<Reward>> Function()? onLoad;
  final List<Reward> created = [];
  final List<Map<String, Object?>> updates = [];

  @override
  Future<List<Reward>> getRewards(int cafeId) async =>
      onLoad == null ? [...rewards] : await onLoad!();

  @override
  Future<Reward> createReward(
    int cafeId, {
    required String name,
    String? description,
    required int pointsCost,
  }) async {
    final item = Reward(
      id: rewards.length + 1,
      cafeId: cafeId,
      name: name,
      description: description,
      pointsCost: pointsCost,
      isActive: true,
    );
    rewards.add(item);
    created.add(item);
    return item;
  }

  @override
  Future<Reward> updateReward(
    int cafeId,
    int rewardId,
    Map<String, Object?> changes,
  ) async {
    final index = rewards.indexWhere((item) => item.id == rewardId);
    final current = rewards[index];
    final changed = Reward(
      id: current.id,
      cafeId: current.cafeId,
      name: changes['name'] as String? ?? current.name,
      description: changes.containsKey('description')
          ? changes['description'] as String?
          : current.description,
      pointsCost: changes['pointsCost'] as int? ?? current.pointsCost,
      isActive: changes['isActive'] as bool? ?? current.isActive,
    );
    rewards[index] = changed;
    updates.add(changes);
    return changed;
  }
}
