part of 'full_app.dart';

class _RewardPreview {
  _RewardPreview(_Json json, this.token)
    : name = json['rewardName'] as String,
      memberId = json['memberId'] as String,
      pointsCost = json['pointsCost'] as int,
      remaining = json['balanceAfter'] as int,
      currentBalance = json['pointsBalance'] as int?,
      expiresAt = json['expiresAt'] as String?;

  final String token, name, memberId;
  final int pointsCost, remaining;
  final int? currentBalance;
  final String? expiresAt;
}

class _RedemptionForm extends StatefulWidget {
  const _RedemptionForm({
    required this.api,
    required this.cafe,
    this.scanRewardCode,
    this.onPending,
  });

  final ApiClient api;
  final _Cafe cafe;
  final Future<String?> Function()? scanRewardCode;
  final ValueChanged<bool>? onPending;

  @override
  State<_RedemptionForm> createState() => _RedemptionFormState();
}

class _RedemptionFormState extends State<_RedemptionForm> {
  final _code = TextEditingController();
  _RewardPreview? _preview;
  _RewardPreview? _confirmedPreview;
  _Json? _result;
  String? _error;
  String? _errorCode;
  bool _busy = false;
  int _generation = 0;

  String get _path => '/api/v1/cafes/${widget.cafe.id}';

  @override
  void didUpdateWidget(covariant _RedemptionForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cafe.id != widget.cafe.id) {
      _generation++;
      _code.clear();
      _preview = null;
      _confirmedPreview = null;
      _result = null;
      _error = null;
      _errorCode = null;
      _busy = false;
    }
  }

  @override
  void dispose() {
    _generation++;
    _code.dispose();
    super.dispose();
  }

  void _reset() {
    _generation++;
    setState(() {
      _code.clear();
      _preview = null;
      _confirmedPreview = null;
      _result = null;
      _error = null;
      _errorCode = null;
      _busy = false;
    });
  }

  Future<void> _scanCode() async {
    final code = await (widget.scanRewardCode != null
        ? widget.scanRewardCode!()
        : _scan(context, BaristaCodeKind.reward));
    if (code == null || !mounted) return;
    _code.text = code;
    await _lookup();
  }

  Future<void> _lookup() async {
    if (_busy) return;
    final code = _code.text.trim();
    if (code.isEmpty) {
      setState(() {
        _preview = null;
        _confirmedPreview = null;
        _result = null;
        _errorCode = null;
        _error = 'Enter the reward code or scan its QR.';
      });
      return;
    }
    if (code.toUpperCase().startsWith('PHERK_MEMBER:')) {
      setState(() {
        _preview = null;
        _confirmedPreview = null;
        _result = null;
        _errorCode = 'WRONG_QR_TYPE';
        _error = 'That is a membership QR. Ask for the reward QR.';
      });
      return;
    }
    if (code.toUpperCase().startsWith('PHERK_REWARD:')) {
      final tokenPart = code.substring('PHERK_REWARD:'.length);
      if (tokenPart.trim().isEmpty ||
          tokenPart.contains(':') ||
          RegExp(r'\s').hasMatch(tokenPart.trim())) {
        setState(() {
          _preview = null;
          _confirmedPreview = null;
          _result = null;
          _errorCode = 'VALIDATION_ERROR';
          _error = 'Enter a valid reward code or scan its QR.';
        });
        return;
      }
    }
    setState(() {
      _preview = null;
      _confirmedPreview = null;
      _result = null;
      _errorCode = null;
    });
    final path = _path;
    await _submit((generation) async {
      final data = await widget.api.post('$path/redemption-preview', {
        'token': code,
      });
      if (!mounted || generation != _generation) return;
      _preview = _RewardPreview(data['redemption'] as _Json, code);
    });
  }

  Future<void> _confirm(_RewardPreview review) {
    final path = _path;
    return _submit((generation) async {
      final data = await widget.api.post('$path/redemptions', {
        'token': review.token,
      });
      if (!mounted || generation != _generation) return;
      _confirmedPreview = review;
      _result = data;
      _preview = null;
      _code.clear();
    }, reviewing: true);
  }

  Future<void> _submit(
    Future<void> Function(int generation) action, {
    bool reviewing = false,
  }) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final generation = ++_generation;
    widget.onPending?.call(true);
    setState(() {
      _busy = true;
      _error = null;
      _errorCode = null;
    });
    try {
      await action(generation);
    } catch (error) {
      if (mounted && generation == _generation) {
        _error = _message(error);
        _errorCode = error is ApiError ? error.code : null;
        if (reviewing &&
            error is ApiError &&
            {
              'QR_EXPIRED',
              'QR_ALREADY_USED',
              'REWARD_CHANGED',
              'REWARD_UNAVAILABLE',
              'INSUFFICIENT_POINTS',
              'REDEMPTION_NOT_FOUND',
            }.contains(error.code)) {
          _preview = null;
        }
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _busy = false);
        widget.onPending?.call(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final preview = _preview;
    return CoffeeInk(
      child: Builder(
        builder: (context) => Card(
          color: PherkColors.umber,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (result != null)
                  _success(context, result)
                else if (preview != null)
                  _review(context, preview)
                else
                  _entry(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _entry() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FilledButton.icon(
        key: const Key('redemption-scan-button'),
        onPressed: _busy ? null : _scanCode,
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('Scan reward QR'),
        style: FilledButton.styleFrom(minimumSize: const Size(48, 64)),
      ),
      const SizedBox(height: 20),
      TextField(
        key: const Key('redemption-code-input'),
        controller: _code,
        enabled: !_busy,
        autocorrect: false,
        enableSuggestions: false,
        decoration: const InputDecoration(labelText: 'Reward code'),
        onSubmitted: (_) => _lookup(),
      ),
      if (_error != null) ...[
        const SizedBox(height: 12),
        _InlineError(_error!),
      ],
      const SizedBox(height: 12),
      OutlinedButton(
        key: const Key('redemption-preview-button'),
        onPressed: _busy ? null : _lookup,
        child: Text(_busy ? 'Checking reward…' : 'Preview reward'),
      ),
    ],
  );

  Widget _review(BuildContext context, _RewardPreview preview) {
    final canSafeRetry =
        _errorCode == 'API_TIMEOUT' || _errorCode == 'API_UNREACHABLE';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(preview.name, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 16),
        _RedemptionFact('Café', widget.cafe.name),
        _RedemptionFact('Member ID', preview.memberId),
        if (preview.currentBalance != null)
          _RedemptionFact(
            'Current balance',
            '${preview.currentBalance} points',
          ),
        _RedemptionFact('Points to deduct', '${preview.pointsCost} points'),
        _RedemptionFact('Balance after', '${preview.remaining} points'),
        const SizedBox(height: 12),
        const Text('Confirm when the reward has been handed to the customer.'),
        if (_error != null) ...[
          const SizedBox(height: 10),
          _InlineError(_error!),
        ],
        if (canSafeRetry) ...[
          const SizedBox(height: 10),
          Container(
            key: const Key('redemption-retry-hint'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: PherkColors.walnut,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              'Connection interrupted. Retry confirmation with the same code to verify whether it was already claimed.',
            ),
          ),
        ],
        const SizedBox(height: 18),
        FilledButton.icon(
          key: const Key('redemption-confirm-button'),
          onPressed: _busy ? null : () => _confirm(preview),
          icon: const Icon(Icons.check),
          label: Text(
            _busy
                ? 'Confirming…'
                : canSafeRetry
                ? 'Retry confirmation'
                : 'Confirm redemption',
          ),
        ),
        TextButton(
          key: const Key('redemption-cancel-button'),
          onPressed: _busy ? null : _reset,
          child: const Text('Use a different code'),
        ),
      ],
    );
  }

  Widget _success(BuildContext context, _Json result) {
    final points = result['pointsSpent'] as int?;
    final replayed = result['replayed'] == true;
    final confirmed = _confirmedPreview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Icon(
            replayed ? Icons.info_outline : Icons.check_circle_outline,
            color: replayed
                ? PherkColors.coffeeAccent
                : PherkColors.coffeeSuccess,
            size: 35,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          replayed ? 'Redemption already recorded' : 'Reward redeemed',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        if (replayed) ...[
          const Text('This reward was already claimed.'),
          const SizedBox(height: 4),
          const Text('Do not hand out another reward.'),
        ],
        if (points != null) Text('$points points deducted.'),
        const SizedBox(height: 10),
        _RedemptionFact('Café', widget.cafe.name),
        if (confirmed != null) ...[
          _RedemptionFact('Reward', confirmed.name),
          _RedemptionFact('Member ID', confirmed.memberId),
        ],
        _RedemptionFact('Redemption reference', '#${result['redemptionId']}'),
        const SizedBox(height: 18),
        FilledButton(
          key: const Key('redemption-reset-button'),
          onPressed: _reset,
          child: const Text('Redeem another reward'),
        ),
      ],
    );
  }
}

class _RedemptionFact extends StatelessWidget {
  const _RedemptionFact(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}
