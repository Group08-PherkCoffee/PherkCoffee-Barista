import 'package:flutter/foundation.dart';

import '../data/purchase_repository.dart';
import '../domain/purchase.dart';

class PurchaseController extends ChangeNotifier {
  PurchaseController({
    required this.repository,
    required this.cafeId,
  });

  final PurchaseRepository repository;
  final int cafeId;

  MemberLookupResult? _selectedMember;
  PurchaseRecord? _lastPurchase;
  bool _isLoading = false;
  bool _isSubmitting = false;
  String? _errorMessage;
  Map<String, String> _fieldErrors = const {};

  MemberLookupResult? get selectedMember => _selectedMember;
  PurchaseRecord? get lastPurchase => _lastPurchase;
  bool get isLoading => _isLoading;
  bool get isSubmitting => _isSubmitting;
  bool get isBusy => _isLoading || _isSubmitting;
  String? get errorMessage => _errorMessage;
  Map<String, String> get fieldErrors => _fieldErrors;

  void selectMember(MemberLookupResult member) {
    _selectedMember = member;
    _errorMessage = null;
    _fieldErrors = const {};
    notifyListeners();
  }

  void clearMember() {
    _selectedMember = null;
    _errorMessage = null;
    _fieldErrors = const {};
    notifyListeners();
  }

  void resetForm() {
    _selectedMember = null;
    _lastPurchase = null;
    _errorMessage = null;
    _fieldErrors = const {};
    _isLoading = false;
    _isSubmitting = false;
    notifyListeners();
  }

  void clearErrors() {
    _errorMessage = null;
    _fieldErrors = const {};
    notifyListeners();
  }

  Future<bool> lookupMember(String rawInput) async {
    final query = rawInput.trim();
    if (query.isEmpty) {
      _fieldErrors = {'member': 'Enter a member ID or scan a QR code.'};
      _errorMessage = 'Member ID or QR code is required.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    _fieldErrors = const {};
    _lastPurchase = null;
    notifyListeners();

    try {
      _selectedMember = await repository.lookupMember(cafeId, query);
      return true;
    } on PurchaseApiException catch (e) {
      _errorMessage = e.message;
      _fieldErrors = e.fields;
      return false;
    } catch (e) {
      _errorMessage = 'Could not find member. Please verify and try again.';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> submitPurchase({
    required String amountText,
    required String receiptReference,
  }) async {
    if (_selectedMember == null) {
      _errorMessage = 'Please select a member first.';
      notifyListeners();
      return false;
    }

    final errors = <String, String>{};
    final cleanedAmount = amountText.replaceAll(r'$', '').trim();
    final parsedAmount = double.tryParse(cleanedAmount);

    if (cleanedAmount.isEmpty || parsedAmount == null || parsedAmount <= 0) {
      errors['amount'] = 'Enter a valid purchase amount greater than \$0.';
    }

    final trimmedReceipt = receiptReference.trim();
    if (trimmedReceipt.isEmpty) {
      errors['receipt'] = 'Receipt reference is required.';
    } else if (trimmedReceipt.length > 80) {
      errors['receipt'] = 'Receipt reference must be 80 characters or fewer.';
    }

    if (errors.isNotEmpty) {
      _fieldErrors = errors;
      _errorMessage = 'Please fix the errors below.';
      notifyListeners();
      return false;
    }

    final amountCents = (parsedAmount! * 100).round();

    _isSubmitting = true;
    _errorMessage = null;
    _fieldErrors = const {};
    notifyListeners();

    try {
      final purchase = await repository.recordPurchase(
        cafeId,
        memberId: _selectedMember!.memberId,
        amountCents: amountCents,
        receiptReference: trimmedReceipt,
      );
      _lastPurchase = purchase;

      // Update the local member's balance with the new balance
      _selectedMember = MemberLookupResult(
        memberId: _selectedMember!.memberId,
        name: _selectedMember!.name,
        pointsBalance: purchase.pointsBalance,
      );
      return true;
    } on PurchaseApiException catch (e) {
      _errorMessage = e.message;
      _fieldErrors = e.fields;
      return false;
    } catch (e) {
      _errorMessage = 'Failed to record purchase. Please try again.';
      return false;
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }
}
