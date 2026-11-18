import 'package:flutter/foundation.dart';

import '../data/reward_repository.dart';
import '../domain/reward.dart';

enum RewardsLoadState { loading, success, empty, error }

class ManageRewardsController extends ChangeNotifier {
  ManageRewardsController({required this.repository, required this.cafeId});

  final RewardRepository repository;
  final int cafeId;

  RewardsLoadState state = RewardsLoadState.loading;
  List<Reward> rewards = const [];
  String? errorMessage;
  bool isSubmitting = false;

  Future<void> load() async {
    state = RewardsLoadState.loading;
    errorMessage = null;
    notifyListeners();
    try {
      rewards = await repository.getRewards(cafeId);
      state = rewards.isEmpty ? RewardsLoadState.empty : RewardsLoadState.success;
    } catch (error) {
      state = RewardsLoadState.error;
      errorMessage = _message(error);
    }
    notifyListeners();
  }

  Future<void> create({
    required String name,
    String? description,
    required int pointsCost,
  }) async {
    await _submit(() => repository.createReward(
          cafeId,
          name: name,
          description: description,
          pointsCost: pointsCost,
        ));
  }

  Future<void> edit(
    Reward reward, {
    required String name,
    String? description,
    required int pointsCost,
  }) async {
    await _submit(() => repository.updateReward(cafeId, reward.id, {
          'name': name,
          'description': description,
          'pointsCost': pointsCost,
        }));
  }

  Future<void> setActive(Reward reward, bool active) async {
    await _submit(() => repository.updateReward(
          cafeId,
          reward.id,
          {'isActive': active},
        ));
  }

  Future<void> _submit(Future<Reward> Function() action) async {
    isSubmitting = true;
    notifyListeners();
    try {
      final changed = await action();
      rewards = [
        for (final reward in rewards)
          if (reward.id == changed.id) changed else reward,
        if (!rewards.any((reward) => reward.id == changed.id)) changed,
      ];
      state = rewards.isEmpty ? RewardsLoadState.empty : RewardsLoadState.success;
    } finally {
      isSubmitting = false;
      notifyListeners();
    }
  }

  String _message(Object error) =>
      error is RewardApiException ? error.message : 'Could not load rewards. Please try again.';
}
