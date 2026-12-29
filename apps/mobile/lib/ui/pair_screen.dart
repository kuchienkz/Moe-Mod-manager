import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_sync/client.dart';
import 'package:moe_ui/moe_ui.dart';
import 'package:qr_code_scanner_plus/qr_code_scanner_plus.dart';

import '../platform/camera.dart';
import '../platform/page.dart';
import '../state/demo.dart';
import '../state/link.dart';
import '../state/theme.dart';
import '../state/viewed_game.dart';
import 'install_app.dart';
import 'privacy_policy.dart';

/// First run (or after unpairing): scan the PC's code, or paste its link.
class PairScreen extends ConsumerStatefulWidget {
  const PairScreen({super.key});

  @override
  ConsumerState<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends ConsumerState<PairScreen> {
  final _link = TextEditingController();
  final _name = TextEditingController(text: 'My phone');
  bool _busy = false;
  ErrorReport? _error;

  /// Pasting the link instead of scanning the code.
  late bool _paste = !_canScan;

  static bool get _canScan =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void dispose() {
    _link.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _pair(String text) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(pairedPcProvider.notifier).pair(text, _name.text.trim());
    } on SyncException catch (e, s) {
      if (mounted) {
        setState(
          () => _error = ErrorReport.from(
            e,
            s,
            message: e.message,
            where: 'Pair',
          ),
        );
      }
    } catch (e, s) {
      if (mounted) {
        setState(
          () => _error = ErrorReport.from(
            e,
            s,
            message: 'Could not pair: ${ErrorReport.brief(e)}',
            where: 'Pair',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() async {
    final text = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const _ScanPage()),
    );
    if (text != null) await _pair(text);
  }

  /// Shows the link field, filled in if the link was copied just before.
  Future<void> _pasteInstead() async {
    setState(() {
      _paste = true;
      _error = null;
    });
    await _fillFromClipboard(onlyLinks: true);
  }

  Future<void> _fillFromClipboard({bool onlyLinks = false}) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted || text.isEmpty) return;
    if (!onlyLinks || text.startsWith(_linkStart)) _link.text = text;
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return const BrowserPairScreen();
    return _PairPage(
      title: 'Connect your PC',
      text: _paste
          ? 'On your PC, open Moe Mod Manager and go to Settings, then Phone '
                'and browsers. Press "Pair a phone", then "Copy link". Both '
                'must be on the same Wi-Fi.'
          : 'On your PC, open Moe Mod Manager and go to Settings, then Phone '
                'and browsers. Press "Pair a phone" and scan the code it '
                'shows. Both must be on the same Wi-Fi.',
      fields: [
        _Labeled(
          'Name for this phone',
          child: TextField(
            controller: _name,
            enabled: !_busy,
            textCapitalization: TextCapitalization.sentences,
            decoration: _field(context),
          ),
        ),
        if (_paste) ...[
          const SizedBox(height: 16),
          _Labeled(
            'Link from the PC',
            child: TextField(
              controller: _link,
              enabled: !_busy,
              autocorrect: false,
              keyboardType: TextInputType.url,
              onSubmitted: _busy ? null : _pair,
              decoration: _field(context).copyWith(
                hintText: '$_linkStart?...',
                suffixIcon: IconButton(
                  tooltip: 'Paste',
                  icon: const MoeIcon(MoeIcons.paste),
                  onPressed: _busy ? null : _fillFromClipboard,
                ),
              ),
            ),
          ),
        ],
        if (_error case final e?) ...[
          const SizedBox(height: 16),
          ErrorNotice(e),
        ],
      ],
      actions: [
        _MainButton(
          _paste ? 'Connect' : 'Scan code',
          busy: _busy,
          onPressed: _paste ? () => _pair(_link.text) : _scan,
        ),
        if (_canScan)
          _QuietButton(
            _paste ? 'Scan the code instead' : 'Paste a link instead',
            onPressed: _busy
                ? null
                : _paste
                ? () => setState(() {
                    _paste = false;
                    _error = null;
                  })
                : _pasteInstead,
          ),
        _QuietButton(
          'Try without a PC',
          onPressed: _busy
              ? null
              : () => ref.read(demoModeProvider.notifier).set(true),
        ),
        _QuietButton(
          'Privacy policy',
          onPressed: () => openPrivacyPolicy(context, ref),
        ),
      ],
    );
  }
}

const _linkStart = 'moe://pair';

/// The web remote before it is paired. Opened from the PC's link (QR
/// code), it pairs at once with the link's key; opened by the bare
/// address, it asks for the code the PC shows.
class BrowserPairScreen extends ConsumerStatefulWidget {
  const BrowserPairScreen({super.key});

  @override
  ConsumerState<BrowserPairScreen> createState() => _BrowserPairState();
}

class _BrowserPairState extends ConsumerState<BrowserPairScreen> {
  final _code = TextEditingController();
  String? _token = pairTokenInLink();
  bool _busy = false;
  ErrorReport? _error;

  @override
  void initState() {
    super.initState();
    if (_token != null) Future.microtask(_pair);
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _useCode() {
    clearPairToken();
    setState(() {
      _token = null;
      _error = null;
    });
  }

  Future<void> _pair() async {
    final code = _code.text.replaceAll(RegExp(r'\s'), '');
    if (_token == null && !RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(
        () => _error = ErrorReport.from(
          'bad code',
          StackTrace.current,
          message: 'Type the 6 digits shown on the PC.',
          where: 'Pair browser',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(pairedPcProvider.notifier)
          .pairBrowser(token: _token, code: _token == null ? code : null);
      offerInstall();
    } catch (e, s) {
      if (mounted) {
        setState(
          () => _error = ErrorReport.from(
            e,
            s,
            message: e is SyncException
                ? e.message
                : 'Could not connect: ${ErrorReport.brief(e)}',
            where: 'Pair browser',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final byLink = _token != null;
    final waiting = byLink && _error == null;
    return _PairPage(
      title: waiting ? 'Connecting to your PC…' : 'Connect your PC',
      text: waiting
          ? 'This takes a moment.'
          : byLink
          ? 'That did not work.'
          : 'On your PC, open Moe Mod Manager and go to Settings, then Phone '
                'and browsers. Scan the code it shows, or press "Show a code" '
                'and type it here.',
      fields: [
        if (waiting)
          const Align(
            alignment: Alignment.centerLeft,
            child: CircularProgressIndicator(),
          ),
        if (!byLink)
          _Labeled(
            'Code from the PC',
            child: TextField(
              controller: _code,
              enabled: !_busy,
              autofocus: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(letterSpacing: 8),
              textAlign: TextAlign.center,
              decoration: _field(context).copyWith(counterText: ''),
              onSubmitted: (_) => _pair(),
            ),
          ),
        if (_error case final e?) ...[
          if (!byLink) const SizedBox(height: 16),
          ErrorNotice(e),
        ],
      ],
      actions: [
        if (!waiting)
          _MainButton(
            byLink ? 'Try again' : 'Connect',
            busy: _busy,
            onPressed: _pair,
          ),
        if (byLink && !waiting)
          _QuietButton(
            'Type a code instead',
            onPressed: _busy ? null : _useCode,
          ),
      ],
    );
  }
}

/// The page both ways of pairing share: a picture, what to do, then the
/// buttons at the bottom, in reach of the thumb. On wide screens all of it
/// sits together in the middle.
class _PairPage extends StatelessWidget {
  const _PairPage({
    required this.title,
    required this.text,
    required this.fields,
    required this.actions,
  });

  final String title;
  final String text;
  final List<Widget> fields;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 600;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => CustomScrollView(
            slivers: [
              SliverPadding(
                // Not a narrower box inside: the sliver measures its child
                // at the full width.
                padding: EdgeInsets.fromLTRB(
                  math.max(24, (box.maxWidth - 420) / 2),
                  24,
                  math.max(24, (box.maxWidth - 420) / 2),
                  16,
                ),
                sliver: SliverFillRemaining(
                  hasScrollBody: false,
                  child: Column(
                    mainAxisAlignment: wide ? .center : .start,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Picture(height: size.height < 700 ? 128 : 188),
                      const SizedBox(height: 28),
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: theme.headlineSmall?.copyWith(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        text,
                        style: theme.bodyLarge?.copyWith(
                          color: MoeColors.of(context).sub,
                        ),
                      ),
                      const SizedBox(height: 20),
                      ...fields,
                      if (wide)
                        const SizedBox(height: 28)
                      else ...[
                        const SizedBox(height: 24),
                        const Spacer(),
                      ],
                      ...actions,
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A PC and a phone with a dotted line between them.
class _Picture extends StatelessWidget {
  const _Picture({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    return ExcludeSemantics(
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            MoeIcon(MoeIcons.pc, size: 84, color: c.text),
            const SizedBox(width: 20),
            const MoeLogo(size: 64),
            const SizedBox(width: 20),
            MoeIcon(MoeIcons.phone, size: 64, color: c.text),
          ],
        ),
      ),
    );
  }
}

/// [child] with its name above it.
class _Labeled extends StatelessWidget {
  const _Labeled(this.label, {required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: MoeColors.of(context).sub),
        ),
        const SizedBox(height: 6),
        child,
      ],
    ),
  );
}

InputDecoration _field(BuildContext context) {
  final c = MoeColors.of(context);
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );
  final line = Theme.of(context).colorScheme.outline;
  return InputDecoration(
    border: border(line),
    enabledBorder: border(line),
    disabledBorder: border(c.line),
    focusedBorder: border(c.text, 2),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
  );
}

class _MainButton extends StatelessWidget {
  const _MainButton(this.label, {required this.busy, required this.onPressed});

  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: busy ? null : onPressed,
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(52),
      textStyle: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w600),
    ),
    child: busy
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              semanticsLabel: 'Connecting',
            ),
          )
        : Text(label),
  );
}

class _QuietButton extends StatelessWidget {
  const _QuietButton(this.label, {required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      child: Text(label),
    ),
  );
}

/// The camera, looking for the PC's code. Dark in every theme.
class _ScanPage extends ConsumerStatefulWidget {
  const _ScanPage();

  @override
  ConsumerState<_ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends ConsumerState<_ScanPage> {
  bool _done = false;
  bool _allowed = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  Future<void> _ask() async {
    final allowed = await askForCamera();
    if (!mounted) return;
    if (allowed) {
      setState(() => _allowed = true);
    } else {
      _fail(
        'The camera is not allowed. Allow it for this app in the '
        "phone's settings, or go back and paste the link.",
      );
    }
  }

  void _onCreated(QRViewController controller) {
    controller.scannedDataStream.listen((code) {
      final v = code.code;
      if (_done || !mounted || v == null || !v.startsWith(_linkStart)) return;
      _done = true;
      Navigator.pop(context, v);
    });
    _checkCamera(controller);
  }

  Future<void> _checkCamera(QRViewController controller) async {
    try {
      final has = await controller.getSystemFeatures();
      if (has.hasBackCamera || has.hasFrontCamera) return;
      _fail(
        'This device cannot scan codes. Go back and paste the link '
        'instead.',
      );
    } on CameraException {
      // Then starting the camera fails too, and that is shown.
    }
  }

  void _fail(String problem) {
    if (mounted && !_done) setState(() => _problem = problem);
  }

  @override
  Widget build(BuildContext context) {
    final choice =
        ref.watch(phoneThemeProvider).value?.choice ?? const ThemeChoice();
    final game = BuiltinGames.byId(ref.watch(viewedGameProvider) ?? '');
    return Theme(
      data: choice.theme(Brightness.dark, game),
      child: Scaffold(
        body: _problem != null
            ? ScanFrame(problem: _problem)
            : Stack(
                fit: StackFit.expand,
                children: [
                  if (_allowed)
                    QRView(
                      key: const ValueKey('camera'),
                      onQRViewCreated: _onCreated,
                      formatsAllowed: const [BarcodeFormat.qrcode],
                      cameraErrorMessage:
                          'The camera did not start. Try again, or go back and '
                          'paste the link.',
                      cameraRetryLabel: 'Try again',
                      // Not seen. It makes the whole picture count, not only
                      // the middle, and puts the error inside the corners.
                      overlay: QrScannerOverlayShape(
                        borderColor: Colors.transparent,
                        overlayColor: Colors.transparent,
                        cutOutSize: 4000,
                        cutOutBottomOffset: ScanFrame.cornersAbove,
                      ),
                    ),
                  const ScanFrame(),
                ],
              ),
      ),
    );
  }
}

/// What is drawn over the camera: corners to aim with, and a way back.
class ScanFrame extends StatelessWidget {
  const ScanFrame({super.key, this.problem});

  /// Why there is no camera picture; null: all is well.
  final String? problem;

  /// How far the middle of the corners is above the middle of the screen.
  static const cornersAbove = 64.0;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    final text = Theme.of(context).textTheme;
    Widget back(String label) => OutlinedButton(
      onPressed: () => Navigator.pop(context),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(100, 48),
        backgroundColor: c.bg,
      ),
      child: Text(label),
    );
    if (problem case final problem?) {
      return ColoredBox(
        color: c.bg,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MoeIcon(MoeIcons.cameraOff, size: 48, color: c.sub),
                  const SizedBox(height: 28),
                  Text(
                    problem,
                    textAlign: TextAlign.center,
                    style: text.bodyLarge,
                  ),
                  const SizedBox(height: 28),
                  back('Back'),
                ],
              ),
            ),
          ),
        ),
      );
    }
    // Only the button takes taps: "Try again" may be under the corners.
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(child: ColoredBox(color: c.bg.withValues(alpha: 0.45))),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IgnorePointer(
                    child: CustomPaint(
                      painter: _Corners(c.accent),
                      child: const SizedBox.square(dimension: 272),
                    ),
                  ),
                  const SizedBox(height: 28),
                  IgnorePointer(
                    child: Text(
                      'Point at the code on your PC',
                      style: text.titleMedium,
                    ),
                  ),
                  const SizedBox(height: 28),
                  back('Cancel'),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Corners extends CustomPainter {
  const _Corners(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const arm = 50.0;
    const r = 24.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final corner = Path()
      ..moveTo(0, arm)
      ..lineTo(0, r)
      ..arcToPoint(const Offset(r, 0), radius: const Radius.circular(r))
      ..lineTo(arm, 0);
    for (final (x, y) in const [
      (1.0, 1.0),
      (-1.0, 1.0),
      (1.0, -1.0),
      (-1.0, -1.0),
    ]) {
      canvas
        ..save()
        ..translate(x > 0 ? 0 : size.width, y > 0 ? 0 : size.height)
        ..scale(x, y)
        ..drawPath(corner, paint)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_Corners old) => old.color != color;
}
