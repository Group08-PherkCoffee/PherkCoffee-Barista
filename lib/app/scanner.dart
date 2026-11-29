part of 'full_app.dart';

enum BaristaCodeKind {
  member('membership', 'PHERK_MEMBER:'),
  reward('reward', 'PHERK_REWARD:');

  const BaristaCodeKind(this.label, this.prefix);
  final String label, prefix;
}

/// Validates a scanned QR payload against the expected [BaristaCodeKind].
({String? value, String? error}) parseBaristaCode(
  String raw,
  BaristaCodeKind expected,
) {
  final trimmed = raw.trim();
  final upper = trimmed.toUpperCase();
  if (expected == BaristaCodeKind.member && upper.startsWith('PHERK_REWARD:')) {
    return (
      value: null,
      error: 'That is a reward QR. Ask the customer for their membership QR.',
    );
  }
  if (expected == BaristaCodeKind.reward && upper.startsWith('PHERK_MEMBER:')) {
    return (
      value: null,
      error: 'That is a membership QR. Ask the customer for their reward QR.',
    );
  }
  if (expected == BaristaCodeKind.member &&
      trimmed.startsWith('PHERK_MEMBER:')) {
    final payload = trimmed.substring('PHERK_MEMBER:'.length).trim();
    if (payload.isNotEmpty &&
        payload.length <= 48 &&
        !payload.contains(':') &&
        !RegExp(r'\s').hasMatch(payload)) {
      return (value: 'PHERK_MEMBER:$payload', error: null);
    }
    return (
      value: null,
      error: 'Ask the customer to show their membership QR.',
    );
  }
  if (expected == BaristaCodeKind.reward &&
      trimmed.startsWith('PHERK_REWARD:')) {
    final payload = trimmed.substring('PHERK_REWARD:'.length).trim();
    if (payload.isNotEmpty &&
        !payload.contains(':') &&
        !RegExp(r'\s').hasMatch(payload)) {
      return (value: 'PHERK_REWARD:$payload', error: null);
    }
    return (value: null, error: 'Ask the customer to show their reward QR.');
  }
  return (
    value: null,
    error: 'Ask the customer to show their ${expected.label} QR.',
  );
}

typedef ScannerViewBuilder = Widget Function(
  BuildContext context, {
  required BaristaCodeKind kind,
  required MobileScannerController controller,
  required Rect scanWindow,
  required void Function(BarcodeCapture capture) onDetect,
  required Widget Function(BuildContext, MobileScannerException) errorBuilder,
  required WidgetBuilder placeholderBuilder,
});

Future<String?> _scan(
  BuildContext context,
  BaristaCodeKind kind, {
  ScannerViewBuilder? scannerViewBuilder,
}) => Navigator.of(context).push<String>(
  MaterialPageRoute(
    builder: (_) => _Scanner(kind, scannerViewBuilder: scannerViewBuilder),
  ),
);

class _Scanner extends StatefulWidget {
  const _Scanner(this.kind, {this.scannerViewBuilder});
  final BaristaCodeKind kind;
  final ScannerViewBuilder? scannerViewBuilder;

  @override
  State<_Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<_Scanner> with WidgetsBindingObserver {
  late final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
    autoStart: widget.scannerViewBuilder == null,
  );
  bool _handled = false;
  bool _disposed = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MobileViewportGuard.isSupported(context)) return;
    final route = ModalRoute.of(context);
    // Removal skips the exit animation, which is suspended by the viewport guard.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && route != null && route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed ||
        _handled ||
        widget.scannerViewBuilder != null ||
        !_controller.value.hasCameraPermission) {
      return;
    }
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        unawaited(_controller.stop());
      case AppLifecycleState.resumed:
        unawaited(_controller.start());
      case AppLifecycleState.detached:
        break;
    }
  }

  void _detect(BarcodeCapture capture) {
    if (_handled || _disposed || !mounted) return;
    String? specificError;
    String? genericError;
    for (final barcode in capture.barcodes) {
      final parsed = parseBaristaCode(barcode.rawValue ?? '', widget.kind);
      if (parsed.value != null) {
        _handled = true;
        if (widget.scannerViewBuilder == null) {
          unawaited(_controller.stop());
        }
        Navigator.pop(context, parsed.value);
        return;
      }
      final err = parsed.error;
      if (err != null) {
        if (err.startsWith('That is a ')) {
          specificError ??= err;
        } else {
          genericError ??= err;
        }
      }
    }
    final nextFeedback =
        specificError ??
        genericError ??
        'Ask the customer to show their ${widget.kind.label} QR.';
    if (_feedback != nextFeedback) {
      setState(() => _feedback = nextFeedback);
    }
  }

  Future<void> _retryCamera() async {
    if (_disposed || widget.scannerViewBuilder != null) return;
    try {
      await _controller.start();
    } catch (_) {
      // MobileScannerState exposes the resulting error to errorBuilder.
    }
  }

  Widget _buildError(BuildContext context, MobileScannerException error) {
    final (message, canRetry) = switch (error.errorCode) {
      MobileScannerErrorCode.permissionDenied => (
        'Camera access was denied. Enable camera permission in device settings, or enter the code manually.',
        true,
      ),
      MobileScannerErrorCode.unsupported => (
        'Camera scanning is not supported on this device or browser. Use manual entry instead.',
        false,
      ),
      _ => (
        'The camera is unavailable right now. Retry or enter the code manually.',
        true,
      ),
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.videocam_off_outlined,
              color: Color(0xFFF0AC8F),
              size: 42,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: _paper),
            ),
            if (canRetry) ...[
              const SizedBox(height: 16),
              OutlinedButton(
                key: const Key('scanner-retry-button'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _paper,
                  side: const BorderSide(color: Color(0xFFF0AC8F)),
                ),
                onPressed: _retryCamera,
                child: const Text('Retry camera'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPlaceholder(BuildContext context) => const ColoredBox(
    color: _coffee,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: Color(0xFFF0AC8F)),
          SizedBox(height: 12),
          Text('Starting camera…', style: TextStyle(color: _paper)),
        ],
      ),
    ),
  );

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _coffee,
    appBar: AppBar(title: Text('Scan ${widget.kind.label} QR')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = math.min(
                  290.0,
                  math.min(constraints.maxWidth, constraints.maxHeight) * .76,
                );
                final window = Rect.fromCenter(
                  center: Offset(
                    constraints.maxWidth / 2,
                    constraints.maxHeight / 2,
                  ),
                  width: size,
                  height: size,
                );
                final customBuilder = widget.scannerViewBuilder;
                if (customBuilder != null) {
                  return customBuilder(
                    context,
                    kind: widget.kind,
                    controller: _controller,
                    scanWindow: window,
                    onDetect: _detect,
                    errorBuilder: _buildError,
                    placeholderBuilder: _buildPlaceholder,
                  );
                }
                return MobileScanner(
                  controller: _controller,
                  scanWindow: window,
                  onDetect: _detect,
                  placeholderBuilder: _buildPlaceholder,
                  overlayBuilder: (_, _) => Center(
                    child: IgnorePointer(
                      child: Container(
                        width: size,
                        height: size,
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: const Color(0xFFF0AC8F),
                            width: 3,
                          ),
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                    ),
                  ),
                  errorBuilder: _buildError,
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _feedback ??
                        'Place the ${widget.kind.label} QR inside the frame.',
                    key: const Key('scanner-feedback'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: _paper),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  key: const Key('scanner-manual-entry-button'),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Use manual entry'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
