import 'package:flutter/foundation.dart';

import '../data/purchase_repository.dart';
import '../domain/purchase.dart';

class PurchaseController extends ChangeNotifier {
  PurchaseController({required this.repository, required this.cafeId});

  final PurchaseRepository repository;
  final int cafeId;

  MemberLookupResult? _selectedMember;
  PurchaseRecord? _lastPurchase;
  bool _disposed = false;
  bool _isLoading = false;
  bool _isSubmitting = false;
  int _generation = 0;
  String? _errorMessage;
  String? _errorCode;
  Map<String, String> _fieldErrors = const {};

  MemberLookupResult? get selectedMember => _selectedMember;
  PurchaseRecord? get lastPurchase => _lastPurchase;
  bool get isLoading => _isLoading;
  bool get isSubmitting => _isSubmitting;
  bool get isBusy => _isLoading || _isSubmitting;
  String? get errorMessage => _errorMessage;
  String? get errorCode => _errorCode;
  Map<String, String> get fieldErrors => _fieldErrors;

  void selectMember(MemberLookupResult member) {
    _generation++;
    _selectedMember = member;
    _errorMessage = null;
    _errorCode = null;
    _fieldErrors = const {};
    notifyListeners();
  }

  void clearMember() {
    _generation++;
    _selectedMember = null;
    _errorMessage = null;
    _errorCode = null;
    _fieldErrors = const {};
    notifyListeners();
  }

  void resetForm() {
    _generation++;
    _selectedMember = null;
    _lastPurchase = null;
    _errorMessage = null;
    _errorCode = null;
    _fieldErrors = const {};
    _isLoading = false;
    _isSubmitting = false;
    notifyListeners();
  }

  void clearErrors() {
    _errorMessage = null;
    _errorCode = null;
    _fieldErrors = const {};
    notifyListeners();
  }

  Future<bool> lookupMember(String rawInput) async {
    if (isBusy) return false;
    final query = rawInput.trim();

    _selectedMember = null;
    _lastPurchase = null;
    _errorMessage = null;
    _errorCode = null;
    _fieldErrors = const {};

    if (query.isEmpty) {
      _fieldErrors = {'member': 'Enter a member ID or scan a QR code.'};
      _errorMessage = 'Member ID or QR code is required.';
      notifyListeners();
      return false;
    }

    if (query.toUpperCase().startsWith('PHERK_REWARD:')) {
      _fieldErrors = {
        'member':
            'That is a reward QR. Scan a membership QR or enter a member ID.',
      };
      _errorMessage =
          'That is a reward QR. Scan a membership QR or enter a member ID.';
      _errorCode = 'WRONG_QR_TYPE';
      notifyListeners();
      return false;
    }

    final hasPrefix = query.startsWith('PHERK_MEMBER:');
    final memberPart = hasPrefix
        ? query.substring('PHERK_MEMBER:'.length)
        : query;
    final trimmedPart = memberPart.trim();
    if (trimmedPart.isEmpty ||
        memberPart.length > 48 ||
        memberPart.contains(':') ||
        RegExp(r'\s').hasMatch(trimmedPart)) {
      _fieldErrors = {
        'member': 'Enter a valid member ID or scan the membership QR.',
      };
      _errorMessage = 'Enter a valid member ID or scan the membership QR.';
      _errorCode = 'VALIDATION_ERROR';
      notifyListeners();
      return false;
    }

    final generation = ++_generation;
    _isLoading = true;
    notifyListeners();

    try {
      final member = await repository.lookupMember(cafeId, query);
      if (_disposed || generation != _generation) return false;
      _selectedMember = member;
      return true;
    } on PurchaseApiException catch (e) {
      if (_disposed || generation != _generation) return false;
      _errorMessage = e.message;
      _errorCode = e.code;
      _fieldErrors = e.fields;
      return false;
    } catch (_) {
      if (_disposed || generation != _generation) return false;
      _errorMessage = 'Could not find member. Please verify and try again.';
      return false;
    } finally {
      if (!_disposed && generation == _generation) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> submitPurchase({
    required String amountText,
    required String receiptReference,
  }) async {
    if (isBusy) return false;
    if (_selectedMember == null) {
      _errorMessage = 'Please select a member first.';
      _errorCode = null;
      notifyListeners();
      return false;
    }

    final errors = <String, String>{};
    final amountCents = parseAmountCents(amountText);
    if (amountCents == null || amountCents <= 0 || amountCents > 100000000) {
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
      _errorCode = null;
      notifyListeners();
      return false;
    }

    final member = _selectedMember!;
    final generation = ++_generation;
    _isSubmitting = true;
    _errorMessage = null;
    _errorCode = null;
    _fieldErrors = const {};
    notifyListeners();

    try {
      final purchase = await repository.recordPurchase(
        cafeId,
        memberId: member.memberId,
        amountCents: amountCents!,
        receiptReference: trimmedReceipt,
      );
      if (_disposed || generation != _generation) return false;
      _lastPurchase = purchase;
      _selectedMember = MemberLookupResult(
        memberId: member.memberId,
        name: member.name,
        pointsBalance: purchase.pointsBalance,
      );
      return true;
    } on PurchaseApiException catch (e) {
      if (_disposed || generation != _generation) return false;
      _errorMessage = e.message;
      _errorCode = e.code;
      _fieldErrors = e.fields;
      return false;
    } catch (_) {
      if (_disposed || generation != _generation) return false;
      _errorMessage = 'Failed to record purchase. Please try again.';
      return false;
    } finally {
      if (!_disposed && generation == _generation) {
        _isSubmitting = false;
        notifyListeners();
      }
    }
  }

  static int? parseAmountCents(String input) {
    final amount = input.trim().replaceFirst(RegExp(r'^\$\s*'), '');
    final parts = RegExp(r'^([0-9]{0,7})(?:[.,]([0-9]{1,2}))?$')
        .firstMatch(amount);
    if (parts == null) return null;
    final dollars = int.tryParse(parts[1]!) ?? 0;
    final cents = int.parse((parts[2] ?? '').padRight(2, '0'));
    return dollars * 100 + cents;
  }

  @override
  void dispose() {
    _generation++;
    _disposed = true;
    super.dispose();
  }
}
