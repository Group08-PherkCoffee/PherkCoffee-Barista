import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/reward_repository.dart';
import '../domain/reward.dart';
import 'manage_rewards_controller.dart';

class ManageRewardsPage extends StatefulWidget {
  const ManageRewardsPage({
    super.key,
    required this.repository,
    required this.cafeId,
    required this.cafeName,
  });

  final RewardRepository repository;
  final int cafeId;
  final String cafeName;

  @override
  State<ManageRewardsPage> createState() => _ManageRewardsPageState();
}

class _ManageRewardsPageState extends State<ManageRewardsPage> {
  late final ManageRewardsController controller;

  @override
  void initState() {
    super.initState();
    controller = ManageRewardsController(
      repository: widget.repository,
      cafeId: widget.cafeId,
    )..load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => Scaffold(
        appBar: MediaQuery.sizeOf(context).width < 760
            ? AppBar(
                backgroundColor: const Color(0xFF442B20),
                foregroundColor: Colors.white,
                title: const Text('PherkCoffee'),
              )
            : null,
        drawer: MediaQuery.sizeOf(context).width < 760
            ? Drawer(child: _Sidebar(cafeName: widget.cafeName))
            : null,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (MediaQuery.sizeOf(context).width >= 760)
              SizedBox(width: 250, child: _Sidebar(cafeName: widget.cafeName)),
            Expanded(
              child: RefreshIndicator(
                onRefresh: controller.load,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.symmetric(
                        horizontal: MediaQuery.sizeOf(context).width >= 1100 ? 64 : 24,
                        vertical: 34,
                      ),
                      sliver: SliverList.list(
                        children: [
                          const Text(
                            'BLOOM & BEAN / LOYALTY',
                            style: TextStyle(
                              color: Color(0xFFA83F23),
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 16,
                            runSpacing: 16,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Manage rewards',
                                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                                          fontSize: MediaQuery.sizeOf(context).width < 500 ? 32 : 42,
                                        ),
                                  ),
                                  const SizedBox(height: 5),
                                  const Text(
                                    'View point costs and choose which rewards members can redeem.',
                                  ),
                                ],
                              ),
                              FilledButton.icon(
                                key: const Key('create-reward-button'),
                                onPressed: controller.isSubmitting ? null : () => _openForm(),
                                icon: const Icon(Icons.add),
                                label: const Text('Create reward'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 34),
                          _CatalogCard(
                            controller: controller,
                            onEdit: (reward) => _openForm(reward),
                            onToggle: _toggle,
                          ),
                          const SizedBox(height: 18),
                          OutlinedButton(
                            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Overview will be connected by the dashboard story.')),
                            ),
                            child: const Text('Back to overview'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openForm([Reward? reward]) async {
    final value = await showDialog<_RewardFormValue>(
      context: context,
      barrierDismissible: !controller.isSubmitting,
      builder: (_) => _RewardFormDialog(reward: reward),
    );
    if (value == null || !mounted) return;
    try {
      if (reward == null) {
        await controller.create(
          name: value.name,
          description: value.description,
          pointsCost: value.pointsCost,
        );
      } else {
        await controller.edit(
          reward,
          name: value.name,
          description: value.description,
          pointsCost: value.pointsCost,
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(reward == null ? 'Reward created.' : 'Reward updated.')),
        );
      }
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _toggle(Reward reward) async {
    try {
      await controller.setActive(reward, !reward.isActive);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(reward.isActive ? 'Reward paused.' : 'Reward resumed.')),
        );
      }
    } catch (error) {
      _showError(error);
    }
  }

  void _showError(Object error) {
    if (!mounted) return;
    final message = error is RewardApiException ? error.message : 'The change could not be saved.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.cafeName});

  final String cafeName;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF442B20),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 18, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  CircleAvatar(
                    radius: 19,
                    backgroundColor: Color(0xFF795243),
                    child: Icon(Icons.coffee, color: Color(0xFFF7E8D8), size: 20),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'PherkCoffee',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Color(0xFFF8E7D7),
                        fontFamily: 'Georgia',
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 50),
              const Text(
                'MANAGER WORKSPACE',
                style: TextStyle(color: Color(0xFFD7A28E), fontSize: 10, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 9),
              Text(
                cafeName,
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: 'Georgia',
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 32),
              const _NavItem(icon: Icons.dashboard_outlined, label: 'Overview'),
              const SizedBox(height: 8),
              const _NavItem(icon: Icons.card_giftcard, label: 'Rewards', selected: true),
              const Spacer(),
              const Text(
                'PHERKCOFFEE  /  DEMO',
                style: TextStyle(color: Color(0xFFC69D8D), fontSize: 9, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.icon, required this.label, this.selected = false});

  final IconData icon;
  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      decoration: BoxDecoration(
        color: selected ? const Color(0xFF795243) : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        children: [
          Icon(icon, color: Colors.white, size: 18),
          const SizedBox(width: 10),
          Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _CatalogCard extends StatelessWidget {
  const _CatalogCard({required this.controller, required this.onEdit, required this.onToggle});

  final ManageRewardsController controller;
  final ValueChanged<Reward> onEdit;
  final ValueChanged<Reward> onToggle;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 270),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFCF7),
        border: Border.all(color: const Color(0xFFE6D8C8)),
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(color: Color(0x0C442B20), blurRadius: 14, offset: Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Reward catalog', style: Theme.of(context).textTheme.headlineSmall)),
              IconButton(
                tooltip: 'Refresh rewards',
                onPressed: controller.state == RewardsLoadState.loading ? null : controller.load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _content(context),
        ],
      ),
    );
  }

  Widget _content(BuildContext context) {
    switch (controller.state) {
      case RewardsLoadState.loading:
        return const Center(
          key: Key('rewards-loading'),
          child: Padding(
            padding: EdgeInsets.all(54),
            child: CircularProgressIndicator(),
          ),
        );
      case RewardsLoadState.empty:
        return const Center(
          key: Key('rewards-empty'),
          child: Padding(
            padding: EdgeInsets.all(38),
            child: Column(
              children: [
                Icon(Icons.card_giftcard_outlined, size: 40, color: Color(0xFFA68C7D)),
                SizedBox(height: 10),
                Text('No rewards yet', style: TextStyle(fontWeight: FontWeight.bold)),
                SizedBox(height: 4),
                Text('Create the first reward for this café.'),
              ],
            ),
          ),
        );
      case RewardsLoadState.error:
        return Center(
          key: const Key('rewards-error'),
          child: Padding(
            padding: const EdgeInsets.all(30),
            child: Column(
              children: [
                const Icon(Icons.error_outline, size: 38, color: Color(0xFFA83F23)),
                const SizedBox(height: 10),
                Text(controller.errorMessage ?? 'Could not load rewards.'),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: controller.load, child: const Text('Try again')),
              ],
            ),
          ),
        );
      case RewardsLoadState.success:
        final compact = MediaQuery.sizeOf(context).width < 860;
        if (compact) {
          return Column(
            children: [
              for (final reward in controller.rewards)
                _RewardTile(
                  reward: reward,
                  disabled: controller.isSubmitting,
                  onEdit: () => onEdit(reward),
                  onToggle: () => onToggle(reward),
                ),
            ],
          );
        }
        return SizedBox(
          width: double.infinity,
          child: DataTable(
            dataRowMinHeight: 64,
            dataRowMaxHeight: 76,
            columns: const [
              DataColumn(label: Text('REWARD')),
              DataColumn(label: Text('POINT COST')),
              DataColumn(label: Text('STATUS')),
              DataColumn(label: Text('ACTIONS')),
            ],
            rows: [
              for (final reward in controller.rewards)
                DataRow(cells: [
                  DataCell(Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(reward.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (reward.description case final description?)
                        Text(description, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  )),
                  DataCell(Text('${reward.pointsCost} pts')),
                  DataCell(_StatusChip(active: reward.isActive)),
                  DataCell(Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Edit ${reward.name}',
                        onPressed: controller.isSubmitting ? null : () => onEdit(reward),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      TextButton(
                        key: Key('toggle-${reward.id}'),
                        onPressed: controller.isSubmitting ? null : () => onToggle(reward),
                        child: Text(reward.isActive ? 'Pause' : 'Resume'),
                      ),
                    ],
                  )),
                ]),
            ],
          ),
        );
    }
  }
}

class _RewardTile extends StatelessWidget {
  const _RewardTile({
    required this.reward,
    required this.disabled,
    required this.onEdit,
    required this.onToggle,
  });

  final Reward reward;
  final bool disabled;
  final VoidCallback onEdit;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(reward.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text('${reward.pointsCost} points'),
                  const SizedBox(height: 7),
                  _StatusChip(active: reward.isActive),
                ],
              ),
            ),
            IconButton(onPressed: disabled ? null : onEdit, icon: const Icon(Icons.edit_outlined)),
            TextButton(
              key: Key('toggle-${reward.id}'),
              onPressed: disabled ? null : onToggle,
              child: Text(reward.isActive ? 'Pause' : 'Resume'),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: active ? const Color(0xFFDCEBDD) : const Color(0xFFE9E1DA),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        active ? 'ACTIVE' : 'PAUSED',
        style: TextStyle(
          color: active ? const Color(0xFF39704A) : const Color(0xFF735C50),
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _RewardFormValue {
  const _RewardFormValue(this.name, this.description, this.pointsCost);

  final String name;
  final String? description;
  final int pointsCost;
}

class _RewardFormDialog extends StatefulWidget {
  const _RewardFormDialog({this.reward});

  final Reward? reward;

  @override
  State<_RewardFormDialog> createState() => _RewardFormDialogState();
}

class _RewardFormDialogState extends State<_RewardFormDialog> {
  final formKey = GlobalKey<FormState>();
  late final TextEditingController nameController;
  late final TextEditingController descriptionController;
  late final TextEditingController costController;

  @override
  void initState() {
    super.initState();
    nameController = TextEditingController(text: widget.reward?.name);
    descriptionController = TextEditingController(text: widget.reward?.description);
    costController = TextEditingController(text: widget.reward?.pointsCost.toString());
  }

  @override
  void dispose() {
    nameController.dispose();
    descriptionController.dispose();
    costController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.reward == null ? 'Create reward' : 'Edit reward'),
      content: SizedBox(
        width: 430,
        child: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  key: const Key('reward-name-field'),
                  controller: nameController,
                  maxLength: 120,
                  decoration: const InputDecoration(labelText: 'Name *'),
                  validator: (value) => value == null || value.trim().isEmpty ? 'Name is required.' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  key: const Key('reward-description-field'),
                  controller: descriptionController,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Description (optional)'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  key: const Key('reward-cost-field'),
                  controller: costController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Points cost *', suffixText: 'pts'),
                  validator: (value) {
                    final parsed = int.tryParse(value ?? '');
                    return parsed == null || parsed <= 0
                        ? 'Enter a positive whole number.'
                        : null;
                  },
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          key: const Key('save-reward-button'),
          onPressed: () {
            if (!formKey.currentState!.validate()) return;
            final description = descriptionController.text.trim();
            Navigator.pop(
              context,
              _RewardFormValue(
                nameController.text.trim(),
                description.isEmpty ? null : description,
                int.parse(costController.text),
              ),
            );
          },
          child: Text(widget.reward == null ? 'Create reward' : 'Save changes'),
        ),
      ],
    );
  }
}
