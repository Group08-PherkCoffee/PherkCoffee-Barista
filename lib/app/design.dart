import 'package:flutter/material.dart';

// Keep this file in sync across the three independently built Flutter apps.
abstract final class PherkColors {
  static const white = Color(0xFFFFFFFF);
  static const neutral = Color(0xFFF7F7F7);
  static const line = Color(0xFFE8E8E8);
  static const espresso = Color(0xFF241A16);
  static const roast = Color(0xFF3D2B23);
  static const caramel = Color(0xFF95603C);
  static const gold = Color(0xFFC9A46C);
  static const text = Color(0xFF252220);
  static const stone = Color(0xFF746D66);
  static const success = Color(0xFF27845B);
  static const warning = Color(0xFFB7791F);
  static const error = Color(0xFFC24141);
  static const selected = Color(0xFFF5ECE3);
  static const smokedBrown = Color(0xFF372A25);
  static const mocha = Color(0xFF47332B);
  static const umber = Color(0xFF543A2F);
  static const walnut = Color(0xFF614334);
  static const coffeeBar = Color(0xFF2C211C);
  static const coffeeInk = Color(0xFFFFF5EB);
  static const coffeeMuted = Color(0xFFDECCBD);
  static const coffeeAccent = Color(0xFFE8C390);
  static const coffeeSuccess = Color(0xFFA5D9B8);
  static const coffeeError = Color(0xFFFFB4A9);
}

const pherkNumerals = [FontFeature.tabularFigures()];

ThemeData pherkTheme({
  bool tintChrome = false,
  bool compactNavigation = false,
}) {
  final scheme = ColorScheme.fromSeed(
    seedColor: PherkColors.caramel,
    primary: PherkColors.espresso,
    onPrimary: PherkColors.white,
    secondary: PherkColors.caramel,
    secondaryContainer: PherkColors.selected,
    onSecondaryContainer: PherkColors.espresso,
    surface: PherkColors.white,
    onSurface: PherkColors.text,
    onSurfaceVariant: PherkColors.stone,
    surfaceContainerLow: PherkColors.neutral,
    outlineVariant: PherkColors.line,
    error: PherkColors.error,
  );
  final base = ThemeData(
    colorScheme: scheme,
    fontFamily: 'Inter',
    visualDensity: VisualDensity.standard,
  );
  const heading = TextStyle(fontFamily: 'Jakarta', fontWeight: FontWeight.w700);
  final button = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
  );
  return base.copyWith(
    scaffoldBackgroundColor: PherkColors.white,
    textTheme: base.textTheme.copyWith(
      displayLarge: heading.copyWith(fontSize: 32),
      displaySmall: heading.copyWith(fontSize: 30),
      headlineMedium: heading.copyWith(fontSize: 24),
      headlineSmall: heading.copyWith(fontSize: 22),
      titleLarge: heading.copyWith(fontSize: 19, fontWeight: FontWeight.w600),
      titleMedium: heading.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.42),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: tintChrome ? PherkColors.coffeeBar : PherkColors.white,
      foregroundColor: tintChrome
          ? PherkColors.coffeeInk
          : PherkColors.espresso,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: CardThemeData(
      color: PherkColors.white,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: PherkColors.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: PherkColors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: PherkColors.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: PherkColors.caramel, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        shape: button,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: button,
        side: const BorderSide(color: PherkColors.line),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: button,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: PherkColors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: tintChrome ? PherkColors.coffeeBar : PherkColors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: tintChrome
          ? PherkColors.coffeeAccent
          : PherkColors.espresso,
      labelTextStyle: tintChrome
          ? WidgetStateProperty.resolveWith(
              (states) => base.textTheme.labelMedium?.copyWith(
                fontSize: compactNavigation ? 11 : null,
                color: states.contains(WidgetState.selected)
                    ? PherkColors.coffeeAccent
                    : PherkColors.coffeeMuted,
              ),
            )
          : null,
      height: 66,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: compactNavigation ? 21 : null,
          color: states.contains(WidgetState.selected)
              ? (tintChrome ? PherkColors.espresso : PherkColors.gold)
              : (tintChrome ? PherkColors.coffeeMuted : PherkColors.stone),
        ),
      ),
    ),
  );
}

// Dark accents sit inside the light workspace and keep controls readable.
class CoffeeInk extends StatelessWidget {
  const CoffeeInk({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme.copyWith(
      primary: PherkColors.coffeeAccent,
      onPrimary: PherkColors.espresso,
      surface: PherkColors.mocha,
      secondaryContainer: PherkColors.walnut,
      onSecondaryContainer: PherkColors.coffeeInk,
      onSurface: PherkColors.coffeeInk,
      onSurfaceVariant: PherkColors.coffeeMuted,
      outlineVariant: PherkColors.walnut,
      error: PherkColors.coffeeError,
    );
    return Theme(
      data: theme.copyWith(
        colorScheme: scheme,
        textTheme: theme.textTheme.apply(
          bodyColor: PherkColors.coffeeInk,
          displayColor: PherkColors.coffeeInk,
        ),
        iconTheme: theme.iconTheme.copyWith(color: PherkColors.coffeeMuted),
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          fillColor: PherkColors.coffeeBar,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: PherkColors.walnut),
          ),
        ),
        textSelectionTheme: theme.textSelectionTheme.copyWith(
          cursorColor: PherkColors.coffeeAccent,
          selectionHandleColor: PherkColors.coffeeAccent,
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: theme.outlinedButtonTheme.style?.copyWith(
            side: const WidgetStatePropertyAll(
              BorderSide(color: PherkColors.coffeeMuted),
            ),
          ),
        ),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: PherkColors.coffeeInk),
        child: child,
      ),
    );
  }
}

class AuthField extends StatelessWidget {
  const AuthField(
    this.label, {
    required this.child,
    this.dense = false,
    super.key,
  });
  final String label;
  final Widget child;
  final bool dense;

  static const inputConstraints = BoxConstraints(minHeight: 56);

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Text(label, style: Theme.of(context).textTheme.labelLarge),
        ),
        SizedBox(height: dense ? 4 : 8),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: child,
        ),
      ],
    ),
  );
}

class PherkDropdown<T> extends StatefulWidget {
  const PherkDropdown({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.triggerLabel,
    this.tinted = false,
    this.lightTrigger = false,
    super.key,
  });

  final String label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T>? onChanged;
  final String? triggerLabel;
  final bool tinted;
  final bool lightTrigger;

  @override
  State<PherkDropdown<T>> createState() => _PherkDropdownState<T>();
}

class _PherkDropdownState<T> extends State<PherkDropdown<T>> {
  final focus = FocusNode();

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => MenuAnchor(
      childFocusNode: focus,
      alignmentOffset: const Offset(0, 8),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(
          widget.tinted ? PherkColors.smokedBrown : PherkColors.white,
        ),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(5),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
        maximumSize: const WidgetStatePropertyAll(Size(360, 320)),
        minimumSize: WidgetStatePropertyAll(
          Size(constraints.maxWidth.clamp(160.0, 280.0).toDouble(), 0),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: PherkColors.line),
          ),
        ),
      ),
      menuChildren: [
        for (final entry in widget.options.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: MenuItemButton(
              onPressed: widget.onChanged == null
                  ? null
                  : () => widget.onChanged!(entry.key),
              style: MenuItemButton.styleFrom(
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                foregroundColor: widget.tinted ? PherkColors.coffeeInk : null,
                backgroundColor: entry.key == widget.value
                    ? (widget.tinted
                          ? PherkColors.walnut
                          : PherkColors.selected)
                    : null,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              trailingIcon: entry.key == widget.value
                  ? const Icon(Icons.check_rounded, size: 18)
                  : null,
              child: Semantics(
                selected: entry.key == widget.value,
                child: Text(
                  entry.value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
      ],
      builder: (context, controller, _) => OutlinedButton(
        focusNode: focus,
        style: widget.lightTrigger
            ? OutlinedButton.styleFrom(
                backgroundColor: PherkColors.white,
                foregroundColor: PherkColors.espresso,
                side: const BorderSide(color: PherkColors.stone),
              )
            : widget.tinted
            ? OutlinedButton.styleFrom(
                backgroundColor: PherkColors.mocha,
                foregroundColor: PherkColors.coffeeInk,
                side: const BorderSide(color: PherkColors.walnut),
              )
            : null,
        onPressed: widget.onChanged == null
            ? null
            : () {
                if (controller.isOpen) {
                  controller.close();
                } else {
                  controller.open();
                }
              },
        child: Row(
          children: [
            Expanded(
              child: Text(
                widget.triggerLabel ??
                    widget.options[widget.value] ??
                    widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                semanticsLabel:
                    '${widget.label}: ${widget.options[widget.value] ?? ''}',
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
          ],
        ),
      ),
    ),
  );
}
