part of 'full_app.dart';

enum _CounterTask {
  earn(
    'Counter',
    'Look up a member and record their purchase.',
    Icons.receipt_long_outlined,
  ),
  redeem(
    'Redeem',
    'Review a reward code before confirming it.',
    Icons.redeem_outlined,
  ),
  account('Account', 'Manage your counter session.', Icons.person_outline);

  const _CounterTask(this.title, this.description, this.icon);
  final String title;
  final String description;
  final IconData icon;
}

class _Counter extends StatefulWidget {
  const _Counter({
    required this.api,
    required this.name,
    required this.cafes,
    required this.signOut,
    this.scannerViewBuilder,
  });

  final ApiClient api;
  final String name;
  final List<_Cafe> cafes;
  final VoidCallback? signOut;
  final ScannerViewBuilder? scannerViewBuilder;

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  late _Cafe _cafe = widget.cafes.first;
  _CounterTask _task = _CounterTask.earn;
  late final _purchases = HttpPurchaseRepository(api: widget.api);

  @override
  void didUpdateWidget(covariant _Counter oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previousCafe = _cafe.id;
    _cafe =
        widget.cafes.where((cafe) => cafe.id == _cafe.id).firstOrNull ??
        widget.cafes.first;
    if (previousCafe != _cafe.id) _busy = false;
  }

  bool _busy = false;

  void _pending(bool busy) {
    if (mounted && _busy != busy) setState(() => _busy = busy);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      centerTitle: false,
      title: Row(
        children: [
          const Expanded(flex: 3, child: _Brand(onCoffee: true)),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Text(
              widget.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: PherkColors.coffeeInk),
            ),
          ),
        ],
      ),
    ),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          Container(
            key: const Key('counter-active-cafe-banner'),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            decoration: const BoxDecoration(
              color: PherkColors.neutral,
              border: Border(bottom: BorderSide(color: _line)),
            ),
            child: Row(
              children: [
                const Icon(Icons.storefront_outlined, color: _rust, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _cafe.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: SingleChildScrollView(
                  key: ValueKey((_cafe.id, _task)),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _task == _CounterTask.redeem
                            ? 'Redeem reward'
                            : _task.title,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(_task.description),
                      const SizedBox(height: 16),
                      if (_task != _CounterTask.account &&
                          widget.cafes.length > 1) ...[
                        _cafePicker(),
                        const SizedBox(height: 16),
                      ],
                      switch (_task) {
                        _CounterTask.earn => PurchaseEntryForm(
                          repository: _purchases,
                          cafeId: _cafe.id,
                          cafeName: _cafe.name,
                          onPending: _pending,
                          scanMemberCode: () => _scan(
                            context,
                            BaristaCodeKind.member,
                            scannerViewBuilder: widget.scannerViewBuilder,
                          ),
                        ),
                        _CounterTask.redeem => _RedemptionForm(
                          api: widget.api,
                          cafe: _cafe,
                          onPending: _pending,
                          scanRewardCode: () => _scan(
                            context,
                            BaristaCodeKind.reward,
                            scannerViewBuilder: widget.scannerViewBuilder,
                          ),
                        ),
                        _CounterTask.account => CoffeeInk(
                          child: Card(
                            margin: EdgeInsets.zero,
                            color: PherkColors.mocha,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: const Icon(Icons.person_outline),
                                    title: Text(widget.name),
                                    subtitle: const Text('Café staff'),
                                  ),
                                  const SizedBox(height: 12),
                                  const Text('Operational café'),
                                  const SizedBox(height: 8),
                                  _cafePicker(),
                                  const SizedBox(height: 16),
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: PherkColors.smokedBrown,
                                    ),
                                    onPressed: widget.signOut,
                                    icon: const Icon(Icons.logout_outlined),
                                    label: const Text('Sign out'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      },
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
        ? null
        : AbsorbPointer(
            absorbing: _busy,
            child: NavigationBar(
              selectedIndex: _task.index,
              onDestinationSelected: _busy
                  ? null
                  : (index) {
                      FocusScope.of(context).unfocus();
                      setState(() => _task = _CounterTask.values[index]);
                    },
              destinations: [
                for (final task in _CounterTask.values)
                  NavigationDestination(
                    icon: Icon(task.icon),
                    label: task.title,
                  ),
              ],
            ),
          ),
  );

  Widget _cafePicker() => PherkDropdown<int>(
    key: const ValueKey('counter-cafe'),
    label: 'Café',
    tinted: true,
    value: _cafe.id,
    options: {for (final cafe in widget.cafes) cafe.id: cafe.name},
    onChanged: _busy || widget.cafes.length == 1
        ? null
        : (id) {
            if (id == _cafe.id) return;
            setState(
              () => _cafe = widget.cafes.firstWhere((cafe) => cafe.id == id),
            );
          },
  );
}
