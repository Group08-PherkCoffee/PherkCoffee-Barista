import 'package:flutter/material.dart';

import '../data/purchase_repository.dart';
import 'purchase_controller.dart';

const _coffee = Color(0xFF432A20);
const _rust = Color(0xFFAE4024);
const _green = Color(0xFF37745C);

class PurchaseEntryForm extends StatefulWidget {
  const PurchaseEntryForm({
    super.key,
    required this.repository,
    required this.cafeId,
    required this.cafeName,
    this.controller,
    this.onScanCamera,
    this.initialMemberCode,
  });

  final PurchaseRepository repository;
  final int cafeId;
  final String cafeName;
  final PurchaseController? controller;
  final VoidCallback? onScanCamera;
  final String? initialMemberCode;

  @override
  State<PurchaseEntryForm> createState() => _PurchaseEntryFormState();
}

class _PurchaseEntryFormState extends State<PurchaseEntryForm> {
  late final PurchaseController controller;
  final TextEditingController memberInput = TextEditingController();
  final TextEditingController amountInput = TextEditingController();
  final TextEditingController receiptInput = TextEditingController();

  @override
  void initState() {
    super.initState();
    controller = widget.controller ??
        PurchaseController(
          repository: widget.repository,
          cafeId: widget.cafeId,
        );

    if (widget.initialMemberCode != null &&
        widget.initialMemberCode!.isNotEmpty) {
      memberInput.text = widget.initialMemberCode!;
      controller.lookupMember(widget.initialMemberCode!);
    }
  }

  @override
  void didUpdateWidget(covariant PurchaseEntryForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialMemberCode != null &&
        widget.initialMemberCode != oldWidget.initialMemberCode &&
        widget.initialMemberCode!.isNotEmpty) {
      memberInput.text = widget.initialMemberCode!;
      controller.lookupMember(widget.initialMemberCode!);
    }
  }

  @override
  void dispose() {
    memberInput.dispose();
    amountInput.dispose();
    receiptInput.dispose();
    if (widget.controller == null) {
      controller.dispose();
    }
    super.dispose();
  }

  void _onReset() {
    controller.resetForm();
    memberInput.clear();
    amountInput.clear();
    receiptInput.clear();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (controller.lastPurchase != null) {
          return _buildSuccessCard(context);
        }
        return _buildFormCard(context);
      },
    );
  }

  Widget _buildFormCard(BuildContext context) {
    final member = controller.selectedMember;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Record purchase',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: _coffee,
                  ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Select a café member, enter the purchase amount, and record points.',
              style: TextStyle(color: Color(0xFF674E43), fontSize: 13),
            ),
            const SizedBox(height: 18),
            if (controller.errorMessage != null &&
                controller.fieldErrors.isEmpty)
              _buildErrorBanner(controller.errorMessage!),

            // Step 1: Member lookup or selected member card
            if (member == null) ...[
              TextField(
                key: const Key('purchase-member-input'),
                controller: memberInput,
                decoration: InputDecoration(
                  labelText: 'Member ID or membership QR',
                  hintText: 'e.g. M1028 or scan QR',
                  errorText: controller.fieldErrors['member'] ??
                      controller.fieldErrors['memberId'],
                  suffixIcon: widget.onScanCamera != null
                      ? IconButton(
                          key: const Key('purchase-camera-button'),
                          icon: const Icon(Icons.qr_code_scanner, color: _rust),
                          tooltip: 'Scan member QR code',
                          onPressed: controller.isBusy ? null : widget.onScanCamera,
                        )
                      : null,
                ),
                onSubmitted: controller.isBusy
                    ? null
                    : (value) => controller.lookupMember(value),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const Key('purchase-lookup-button'),
                icon: controller.isLoading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.search),
                label: Text(
                  controller.isLoading ? 'Looking up…' : 'Look up member',
                ),
                onPressed: controller.isBusy
                    ? null
                    : () => controller.lookupMember(memberInput.text),
              ),
            ] else ...[
              // Member is selected
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF6EFE6),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE5D5C5)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: _rust,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.person, color: Colors.white),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            member.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: _coffee,
                            ),
                          ),
                          Text(
                            'Member ID: ${member.memberId} · Balance: ${member.pointsBalance} pts',
                            style: const TextStyle(
                              color: Color(0xFF674E43),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      key: const Key('purchase-change-member-button'),
                      onPressed: controller.isBusy
                          ? null
                          : () {
                              controller.clearMember();
                              memberInput.clear();
                            },
                      child: const Text('Change'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Step 2: Amount and Receipt inputs
              TextField(
                key: const Key('purchase-amount-input'),
                controller: amountInput,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Purchase amount',
                  prefixText: r'$ ',
                  hintText: '0.00',
                  errorText: controller.fieldErrors['amount'] ??
                      controller.fieldErrors['amountCents'],
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('purchase-receipt-input'),
                controller: receiptInput,
                decoration: InputDecoration(
                  labelText: 'Receipt reference',
                  hintText: 'e.g. BB-1048',
                  helperText: 'Unique receipt reference for this café',
                  errorText: controller.fieldErrors['receipt'] ??
                      controller.fieldErrors['receiptReference'],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const Key('purchase-submit-button'),
                icon: controller.isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_circle_outline),
                label: Text(
                  controller.isSubmitting ? 'Recording purchase…' : 'Award points',
                ),
                onPressed: controller.isBusy
                    ? null
                    : () => controller.submitPurchase(
                          amountText: amountInput.text,
                          receiptReference: receiptInput.text,
                        ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSuccessCard(BuildContext context) {
    final purchase = controller.lastPurchase!;
    final member = controller.selectedMember;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'MEMBERSHIP / COMPLETE',
              style: TextStyle(
                color: _rust,
                fontWeight: FontWeight.w800,
                fontSize: 11,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              purchase.awardedPoints > 0
                  ? '${purchase.awardedPoints} points added'
                  : '0 points earned',
              style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    color: _coffee,
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 6),
            Text(
              'The member now has ${purchase.pointsBalance} points at ${widget.cafeName}.',
              style: const TextStyle(color: Color(0xFF674E43), fontSize: 14),
            ),
            const SizedBox(height: 18),
            if (purchase.replayed)
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F1EC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFC6E0D2)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline, color: _green, size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Duplicate receipt replayed · No extra points were awarded.',
                        style: TextStyle(
                          color: _green,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFFF9F4EC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE9DEC8)),
              ),
              child: Column(
                children: [
                  _summaryRow(
                    'Member',
                    member != null
                        ? '${member.name} (${member.memberId})'
                        : 'Customer',
                  ),
                  const Divider(height: 18),
                  _summaryRow('Receipt reference', purchase.receiptReference),
                  const Divider(height: 18),
                  _summaryRow(
                    'Purchase amount',
                    r'$' + purchase.amountDollars.toStringAsFixed(2),
                  ),
                  const Divider(height: 18),
                  _summaryRow(
                    'Points earned',
                    purchase.awardedPoints > 0
                        ? '+${purchase.awardedPoints} points'
                        : '0 points',
                    highlight: true,
                    positive: purchase.awardedPoints > 0,
                  ),
                  const Divider(height: 18),
                  _summaryRow(
                    'Updated ${widget.cafeName} balance',
                    '${purchase.pointsBalance} points',
                    highlight: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              key: const Key('purchase-reset-button'),
              icon: const Icon(Icons.add),
              label: const Text('Record another purchase'),
              onPressed: _onReset,
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryRow(
    String label,
    String value, {
    bool highlight = false,
    bool positive = false,
  }) =>
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(color: Color(0xFF674E43), fontSize: 14),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
              color: highlight
                  ? (positive ? _green : _coffee)
                  : _coffee,
            ),
          ),
        ],
      );

  Widget _buildErrorBanner(String message) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFCE8E6),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFF5C6CB)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: _rust, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: _rust,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      );
}
