import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/api_client.dart';
import 'mobile_viewport.dart';
import 'design.dart';
import '../purchases/data/purchase_repository.dart';
import '../purchases/presentation/purchase_entry_form.dart';

part 'counter.dart';
part 'redemption.dart';
part 'scanner.dart';

const _coffee = PherkColors.espresso;
const _rust = PherkColors.caramel;
const _paper = PherkColors.white;
const _line = PherkColors.line;

typedef _Json = Map<String, dynamic>;
typedef _Cafe = ({int id, String name});

class BaristaApplication extends StatelessWidget {
  const BaristaApplication({
    super.key,
    required this.api,
    this.scannerViewBuilder,
  });

  final ApiClient api;
  final ScannerViewBuilder? scannerViewBuilder;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PherkCoffee Barista',
      debugShowCheckedModeBanner: false,
      theme: pherkTheme(tintChrome: true),
      themeMode: ThemeMode.light,
      builder: (_, navigator) => MobileViewportGuard(child: navigator!),
      home: _BaristaSession(api: api, scannerViewBuilder: scannerViewBuilder),
    );
  }
}

class _BaristaSession extends StatefulWidget {
  const _BaristaSession({required this.api, this.scannerViewBuilder});
  final ApiClient api;
  final ScannerViewBuilder? scannerViewBuilder;

  @override
  State<_BaristaSession> createState() => _BaristaSessionState();
}

class _BaristaSessionState extends State<_BaristaSession>
    with WidgetsBindingObserver {
  List<_Cafe> _cafes = const [];
  String? _name;
  String? _notice;
  bool _signingOut = false;
  bool _supported = true;
  bool _foreground = true;
  bool _checkingCafes = false;
  bool _hasOperationalContext = false;
  Timer? _eligibilityTimer;

  @override
  void initState() {
    super.initState();
    widget.api.onSessionExpired = _handleSessionExpired;
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  @override
  void didUpdateWidget(covariant _BaristaSession oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api) {
      if (oldWidget.api.onSessionExpired == _handleSessionExpired) {
        oldWidget.api.onSessionExpired = null;
      }
      widget.api.onSessionExpired = _handleSessionExpired;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final supported = MobileViewportGuard.isSupported(context);
    if (supported == _supported) return;
    _supported = supported;
    _setRefreshSchedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _setRefreshSchedule();
  }

  void _setRefreshSchedule({bool refreshNow = true}) {
    _eligibilityTimer?.cancel();
    _eligibilityTimer = null;
    if (!_supported ||
        !_foreground ||
        _name == null ||
        !_hasOperationalContext) {
      return;
    }
    if (refreshNow) unawaited(_refreshCafes());
    _eligibilityTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(_refreshCafes());
    });
  }

  Future<void> _refreshCafes() async {
    final session = widget.api.token;
    if (_checkingCafes ||
        _signingOut ||
        _name == null ||
        session == null ||
        !_supported ||
        !_foreground) {
      return;
    }
    _checkingCafes = true;
    try {
      final user = (await widget.api.get('/api/v1/me'))['user'] as _Json;
      final cafes = await _staffCafes(user);
      if (!mounted || widget.api.token != session || _signingOut) return;
      if (listEquals(_cafes, cafes)) return;
      if (_cafes.any((cafe) => !cafes.any((next) => next.id == cafe.id))) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
      setState(() => _cafes = cafes);
    } on ApiError {
      // Preserve known context during a transient failure. The server still
      // checks availability and active assignment on operational requests.
    } finally {
      _checkingCafes = false;
    }
  }

  @override
  void dispose() {
    _eligibilityTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (widget.api.onSessionExpired == _handleSessionExpired) {
      widget.api.onSessionExpired = null;
    }
    super.dispose();
  }

  void _handleSessionExpired() {
    if (!mounted || _name == null) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
    setState(() {
      _name = null;
      _cafes = const [];
      _notice = 'Your session expired. Sign in again.';
    });
    _eligibilityTimer?.cancel();
  }

  Future<void> _signIn(String email, String password) async {
    final response = await widget.api.post('/api/v1/sessions', {
      'email': email,
      'password': password,
    });
    widget.api.token = response['token'] as String;
    try {
      final user = response['user'] as _Json;
      final assignments = (user['roles'] as List).cast<_Json>();
      if (!assignments.any(_counterRole)) {
        throw const ApiError(
          'This account has no café staff assignment. Ask your café manager for access.',
        );
      }
      final cafes = await _staffCafes(user);
      if (cafes.isEmpty) {
        throw const ApiError(
          'Your assigned cafés are temporarily unavailable for counter operations. Ask your café manager for details.',
        );
      }
      if (mounted) {
        setState(() {
          _name = user['name'] as String;
          _cafes = cafes;
          _notice = null;
        });
        _hasOperationalContext = user['operationalCafeIds'] is List;
        _setRefreshSchedule(refreshNow: false);
      }
    } catch (_) {
      final priorHandler = widget.api.onSessionExpired;
      widget.api.onSessionExpired = null;
      try {
        await widget.api.delete('/api/v1/sessions/current');
      } on ApiError {
        // A failed sign-in must clear its local token even if the API is unreachable.
      } finally {
        widget.api.token = null;
        widget.api.onSessionExpired = priorHandler;
      }
      rethrow;
    }
  }

  bool _counterRole(_Json role) =>
      role['role'] == 'staff' || role['role'] == 'manager';

  Future<List<_Cafe>> _staffCafes(_Json user) async {
    final eligible = (user['operationalCafeIds'] as List?)?.toSet();
    final roles = (user['roles'] as List).cast<_Json>();
    final ids = <int>{};
    final named = <_Cafe>[];
    for (final role in roles.where(_counterRole)) {
      final id = role['cafeId'] as int;
      if ((eligible != null && !eligible.contains(id)) || !ids.add(id)) {
        continue;
      }
      final name = role['cafeName'];
      if (name is String && name.trim().isNotEmpty) {
        named.add((id: id, name: name.trim()));
      }
    }
    if (named.length == ids.length) return named;
    final catalog = await widget.api.get('/api/v1/cafes');
    return [
      for (final cafe in (catalog['cafes'] as List).cast<_Json>())
        if (ids.contains(cafe['id']))
          (id: cafe['id'] as int, name: cafe['name'] as String),
    ];
  }

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    _eligibilityTimer?.cancel();
    final session = widget.api.token;
    String? notice;
    try {
      await widget.api.delete('/api/v1/sessions/current');
    } on ApiError catch (error) {
      if (error.status != 401) {
        notice =
            'Signed out on this device. The server could not confirm sign-out.';
      }
    } finally {
      if (widget.api.token == session || widget.api.token == null) {
        widget.api.token = null;
        if (mounted) {
          Navigator.of(context).popUntil((route) => route.isFirst);
          ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
          setState(() {
            _name = null;
            _cafes = const [];
            _notice = notice;
            _signingOut = false;
          });
        }
      } else if (mounted) {
        setState(() => _signingOut = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => _name == null
      ? _SignIn(onSignIn: _signIn, notice: _notice)
      : _cafes.isEmpty
      ? Scaffold(
          appBar: AppBar(title: const _Brand()),
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Your assigned cafés are temporarily unavailable for counter operations.',
                  ),
                  TextButton(
                    onPressed: _refreshCafes,
                    child: const Text('Refresh café access'),
                  ),
                  TextButton(
                    onPressed: _signingOut ? null : _signOut,
                    child: const Text('Sign out'),
                  ),
                ],
              ),
            ),
          ),
        )
      : _Counter(
          api: widget.api,
          name: _name!,
          cafes: _cafes,
          signOut: _signingOut ? null : _signOut,
          scannerViewBuilder: widget.scannerViewBuilder,
        );
}

class _SignIn extends StatefulWidget {
  const _SignIn({required this.onSignIn, this.notice});
  final Future<void> Function(String, String) onSignIn;
  final String? notice;

  @override
  State<_SignIn> createState() => _SignInState();
}

class _SignInState extends State<_SignIn> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  bool _obscure = true;
  Object? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSignIn(_email.text.trim(), _password.text);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: CoffeeInk(
                child: Card(
                  margin: EdgeInsets.zero,
                  color: PherkColors.mocha,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _Brand(onCoffee: true),
                        const SizedBox(height: 14),
                        AutofillGroup(
                          child: Form(
                            key: _form,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Staff sign-in',
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineMedium
                                      ?.copyWith(color: PherkColors.coffeeInk),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Use your café staff account to open the counter.',
                                ),
                                if (widget.notice != null) ...[
                                  const SizedBox(height: 16),
                                  Container(
                                    key: const Key('sign-in-notice'),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: PherkColors.walnut,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: PherkColors.walnut,
                                      ),
                                    ),
                                    child: Text(widget.notice!),
                                  ),
                                ],
                                const SizedBox(height: 16),
                                AuthField(
                                  'Email',
                                  dense: true,
                                  child: TextFormField(
                                    controller: _email,
                                    enabled: !_busy,
                                    keyboardType: TextInputType.emailAddress,
                                    textInputAction: TextInputAction.next,
                                    autofillHints: const [
                                      AutofillHints.username,
                                    ],
                                    decoration: const InputDecoration(
                                      constraints: AuthField.inputConstraints,
                                    ),
                                    validator: (value) =>
                                        value == null || value.trim().isEmpty
                                        ? 'Enter your email.'
                                        : null,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                AuthField(
                                  'Password',
                                  dense: true,
                                  child: TextFormField(
                                    controller: _password,
                                    enabled: !_busy,
                                    obscureText: _obscure,
                                    autofillHints: const [
                                      AutofillHints.password,
                                    ],
                                    decoration: InputDecoration(
                                      constraints: AuthField.inputConstraints,
                                      suffixIcon: IconButton(
                                        tooltip: _obscure
                                            ? 'Show password'
                                            : 'Hide password',
                                        onPressed: () => setState(
                                          () => _obscure = !_obscure,
                                        ),
                                        icon: Icon(
                                          _obscure
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                        ),
                                      ),
                                    ),
                                    onFieldSubmitted: (_) => _submit(),
                                    validator: (value) =>
                                        value == null || value.isEmpty
                                        ? 'Enter your password.'
                                        : null,
                                  ),
                                ),
                                if (_error != null) ...[
                                  const SizedBox(height: 16),
                                  _InlineError(_message(_error!)),
                                ],
                                const SizedBox(height: 16),
                                FilledButton(
                                  onPressed: _busy ? null : _submit,
                                  child: Text(
                                    _busy ? 'Signing in…' : 'Sign in',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Brand extends StatelessWidget {
  const _Brand({this.onCoffee = false});
  final bool onCoffee;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(
        Icons.coffee_rounded,
        color: onCoffee ? PherkColors.coffeeAccent : PherkColors.caramel,
        size: 26,
      ),
      const SizedBox(width: 10),
      Flexible(
        child: Text(
          'PherkCoffee Barista',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: onCoffee ? PherkColors.coffeeInk : _coffee,
            fontFamily: 'Jakarta',
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
      ),
    ],
  );
}

class _InlineError extends StatelessWidget {
  const _InlineError(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error, height: 1.4),
    ),
  );
}

String _message(Object error) =>
    error is ApiError ? error.message : 'Something went wrong. Try again.';
