import 'package:flutter/material.dart';

import '../../app/design.dart';
import '../data/purchase_repository.dart';
import 'purchase_controller.dart';

class PurchaseEntryForm extends StatefulWidget {
  const PurchaseEntryForm({
    super.key,
    required this.repository,
    required this.cafeId,
    required this.cafeName,
    this.scanMemberCode,
    this.onPending,
  });

  final PurchaseRepository repository;
  final int cafeId;
  final String cafeName;
  final Future<String?> Function()? scanMemberCode;
  final ValueChanged<bool>? onPending;

  @override
  State<PurchaseEntryForm> createState() => _PurchaseEntryFormState();
}

class _PurchaseEntryFormState extends State<PurchaseEntryForm> {
  late PurchaseController _controller;
  final _member = TextEditingController();
  final _amount = TextEditingController();
  final _receipt = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller = PurchaseController(
      repository: widget.repository,
      cafeId: widget.cafeId,
    );
    _amount.addListener(_onDraftChanged);
    _receipt.addListener(_onDraftChanged);
  }

  @override
  void didUpdateWidget(covariant PurchaseEntryForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cafeId != widget.cafeId ||
        oldWidget.repository != widget.repository) {
      _controller.dispose();
      _controller = PurchaseController(
        repository: widget.repository,
        cafeId: widget.cafeId,
      );
      _member.clear();
      _amount.clear();
      _receipt.clear();
    }
  }

  void _onDraftChanged() {
    if (mounted && _controller.selectedMember != null) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _amount.removeListener(_onDraftChanged);
    _receipt.removeListener(_onDraftChanged);
    _controller.dispose();
    _member.dispose();
    _amount.dispose();
    _receipt.dispose();
    super.dispose();
  }

  void _reset() {
    _member.clear();
    _amount.clear();
    _receipt.clear();
    _controller.resetForm();
  }

  Future<void> _scan() async {
    final code = await widget.scanMemberCode?.call();
    if (!mounted || code == null) return;
    _member.text = code;
    await _lookupMember(code);
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    await _whilePending(
      () => _controller.submitPurchase(
        amountText: _amount.text,
        receiptReference: _receipt.text,
      ),
    );
  }

  Future<void> _lookupMember(String code) =>
      _whilePending(() => _controller.lookupMember(code));

  Future<void> _whilePending(Future<void> Function() request) async {
    if (_controller.isBusy) return;
    final controller = _controller;
    widget.onPending?.call(true);
    try {
      await request();
    } finally {
      if (mounted && identical(controller, _controller)) {
        widget.onPending?.call(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => CoffeeInk(
    child: AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Card(
        color: PherkColors.mocha,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: _controller.lastPurchase != null
              ? _success(context)
              : _controller.selectedMember == null
              ? _lookup(context)
              : _purchase(context),
        ),
      ),
    ),
  );

  Widget _lookup(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.scanMemberCode != null) ...[
        FilledButton.icon(
          key: const Key('purchase-camera-button'),
          onPressed: _controller.isBusy ? null : _scan,
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Scan membership QR'),
          style: FilledButton.styleFrom(minimumSize: const Size(48, 64)),
        ),
        const SizedBox(height: 20),
      ],
      TextField(
        key: const Key('purchase-member-input'),
        controller: _member,
        enabled: !_controller.isBusy,
        autocorrect: false,
        enableSuggestions: false,
        textCapitalization: TextCapitalization.characters,
        decoration: InputDecoration(
          labelText: 'Member ID or QR code',
          errorText:
              _controller.fieldErrors['member'] ??
              _controller.fieldErrors['memberId'],
        ),
        onSubmitted: _controller.isBusy ? null : _lookupMember,
      ),
      _error(context, const {'member', 'memberId'}),
      const SizedBox(height: 12),
      OutlinedButton(
        key: const Key('purchase-lookup-button'),
        onPressed: _controller.isBusy
            ? null
            : () => _lookupMember(_member.text),
        child: Text(_controller.isLoading ? 'Looking up…' : 'Look up member'),
      ),
    ],
  );

  Widget _purchase(BuildContext context) {
    final member = _controller.selectedMember!;
    final previewCents = PurchaseController.parseAmountCents(_amount.text);
    final previewReceipt = _receipt.text.trim();
    final showReview =
        previewCents != null &&
        previewCents > 0 &&
        previewCents <= 100000000 &&
        previewReceipt.isNotEmpty &&
        previewReceipt.length <= 80;
    final canSafeRetry =
        _controller.errorCode == 'API_TIMEOUT' ||
        _controller.errorCode == 'API_UNREACHABLE';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: PherkColors.walnut,
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: Row(
            children: [
              const Icon(Icons.person_outline),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      'Member ID: ${member.memberId} · Balance: ${member.pointsBalance} pts',
                    ),
                  ],
                ),
              ),
              TextButton(
                key: const Key('purchase-change-member-button'),
                onPressed: _controller.isBusy ? null : _reset,
                child: const Text('Change'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text('Record purchase', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 14),
        TextField(
          key: const Key('purchase-amount-input'),
          controller: _amount,
          enabled: !_controller.isBusy,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: 'Purchase amount (USD)',
            prefixText: r'$ ',
            hintText: '0.00',
            errorText:
                _controller.fieldErrors['amount'] ??
                _controller.fieldErrors['amountCents'],
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('purchase-receipt-input'),
          controller: _receipt,
          enabled: !_controller.isBusy,
          decoration: InputDecoration(
            labelText: 'Receipt reference',
            errorText:
                _controller.fieldErrors['receipt'] ??
                _controller.fieldErrors['receiptReference'],
          ),
          onSubmitted: (_) => _submit(),
        ),
        _error(context, const {
          'amount',
          'amountCents',
          'receipt',
          'receiptReference',
        }),
        if (canSafeRetry) ...[
          const SizedBox(height: 12),
          Container(
            key: const Key('purchase-retry-hint'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: PherkColors.walnut,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              'Connection interrupted. Keep the same receipt reference and retry safely.',
            ),
          ),
        ],
        if (showReview) ...[
          const SizedBox(height: 16),
          Container(
            key: const Key('purchase-review-summary'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: PherkColors.smokedBrown,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: PherkColors.walnut),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Review transaction',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                _Summary('Café', widget.cafeName),
                _Summary('Member', '${member.name} (${member.memberId})'),
                _Summary('Amount', _formatDollars(previewCents)),
                _Summary('Receipt', previewReceipt),
                const SizedBox(height: 4),
                const Text(
                  'Points will be calculated by the server when recorded.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('purchase-submit-button'),
          onPressed: _controller.isBusy ? null : _submit,
          child: Text(
            _controller.isSubmitting
                ? 'Recording purchase…'
                : canSafeRetry
                ? 'Retry award points'
                : 'Award points',
          ),
        ),
      ],
    );
  }

  static String _formatDollars(int cents) {
    final remainder = (cents % 100).toString().padLeft(2, '0');
    return '\$${cents ~/ 100}.$remainder';
  }

  Widget _success(BuildContext context) {
    final purchase = _controller.lastPurchase!;
    final member = _controller.selectedMember!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Icon(
            purchase.replayed ? Icons.info_outline : Icons.check_circle_outline,
            color: purchase.replayed
                ? PherkColors.coffeeAccent
                : PherkColors.coffeeSuccess,
            size: 35,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          purchase.replayed
              ? 'Receipt already recorded'
              : purchase.awardedPoints > 0
              ? '${purchase.awardedPoints} points added'
              : '0 points earned',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        Text(
          'The member now has ${purchase.pointsBalance} points at ${widget.cafeName}.',
        ),
        if (purchase.replayed) ...[
          const SizedBox(height: 10),
          const Text(
            'Duplicate receipt replayed · No extra points were awarded.',
          ),
        ],
        const SizedBox(height: 14),
        _Summary('Member', '${member.name} (${member.memberId})'),
        _Summary('Receipt reference', purchase.receiptReference),
        _Summary('Purchase amount', _formatDollars(purchase.amountCents)),
        _Summary(
          purchase.replayed ? 'Original points earned' : 'Points earned',
          purchase.awardedPoints == 0
              ? '0 points'
              : '+${purchase.awardedPoints} points',
        ),
        _Summary('Current balance', '${purchase.pointsBalance} points'),
        const SizedBox(height: 18),
        FilledButton(
          key: const Key('purchase-reset-button'),
          onPressed: _reset,
          child: const Text('Record another purchase'),
        ),
      ],
    );
  }

  Widget _error(BuildContext context, Set<String> visibleFields) {
    final error = _controller.errorMessage;
    final fields = _controller.fieldErrors.keys;
    if (error == null ||
        (fields.isNotEmpty && fields.every(visibleFields.contains))) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Semantics(
        liveRegion: true,
        child: Text(
          error,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary(this.label, this.value);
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
