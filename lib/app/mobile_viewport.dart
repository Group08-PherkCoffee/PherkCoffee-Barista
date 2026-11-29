import 'package:flutter/material.dart';

import 'design.dart';

class MobileViewportGuard extends StatefulWidget {
  const MobileViewportGuard({super.key, required this.child});

  final Widget child;
  static const breakpoint = 600.0;

  static bool isSupported(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ViewportScope>()?.supported ??
      true;

  @override
  State<MobileViewportGuard> createState() => _MobileViewportGuardState();
}

class _MobileViewportGuardState extends State<MobileViewportGuard> {
  bool _opened = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final supported = constraints.maxWidth < MobileViewportGuard.breakpoint;
      if (supported) _opened = true;
      final width = supported
          ? constraints.maxWidth
          : MobileViewportGuard.breakpoint - 1;
      return Stack(
        fit: StackFit.expand,
        children: [
          if (_opened)
            _ViewportScope(
              supported: supported,
              child: Offstage(
                offstage: !supported,
                child: TickerMode(
                  enabled: supported,
                  child: ExcludeFocus(
                    excluding: !supported,
                    child: Center(
                      child: SizedBox(
                        width: width,
                        height: constraints.maxHeight,
                        child: MediaQuery(
                          data: MediaQuery.of(
                            context,
                          ).copyWith(size: Size(width, constraints.maxHeight)),
                          child: widget.child,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (!supported) const _UnsupportedScreen(),
        ],
      );
    },
  );
}

class _ViewportScope extends InheritedWidget {
  const _ViewportScope({required this.supported, required super.child});

  final bool supported;

  @override
  bool updateShouldNotify(_ViewportScope oldWidget) =>
      supported != oldWidget.supported;
}

class _UnsupportedScreen extends StatelessWidget {
  const _UnsupportedScreen();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    height: 88,
                    width: 88,
                    decoration: BoxDecoration(
                      color: PherkColors.espresso,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Icon(
                      Icons.phone_iphone_rounded,
                      size: 44,
                      color: PherkColors.gold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'PherkCoffee Barista',
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Mobile experience only',
                    style: theme.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Open PherkCoffee Barista on a smartphone to scan codes and run the café counter.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
