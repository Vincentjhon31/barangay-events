import 'dart:async';

import 'package:camera/camera.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'group_qr.dart';
import 'l10n/app_localizations.dart';

/// Opens the group QR scanner and returns the group code it read, or null
/// if the user backed out. A variable so widget tests, which have no
/// camera, can swap in a fake scan.
Future<String?> Function(BuildContext context) scanGroupQrCode = (context) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => const QrScanPage()),
  );
};

/// Scans a group's invite QR with the in-app camera (the same `camera`
/// plugin as Add Event's camera) and pops with the group code. Phones feed
/// live frames to the decoder; Windows and the web, whose camera plugins
/// have no frame stream, take a quiet snapshot about once a second instead.
/// "Choose a QR image" reads a QR someone sent as a picture.
class QrScanPage extends StatefulWidget {
  const QrScanPage({super.key});

  @override
  State<QrScanPage> createState() => _QrScanPageState();
}

enum _CameraProblem { none, noCamera, denied, failed }

class _QrScanPageState extends State<QrScanPage> with WidgetsBindingObserver {
  List<CameraDescription> _cameras = const [];
  int _cameraIndex = 0;
  CameraController? _controller;
  _CameraProblem _problem = _CameraProblem.none;

  /// A frame/snapshot is being decoded; later frames are dropped meanwhile.
  bool _decoding = false;
  DateTime _lastFrameAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _snapshotTimer;
  bool _done = false;
  bool _pickingImage = false;

  /// The last QR text that wasn't a group invite, so its warning shows once
  /// rather than on every frame.
  String? _lastForeignText;

  static bool get _isMobile =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _snapshotTimer?.cancel();
    unawaited(_release(_controller));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isMobile) return;
    final controller = _controller;
    if (state == AppLifecycleState.inactive && controller != null) {
      _controller = null;
      unawaited(_release(controller));
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed && _controller == null && _cameras.isNotEmpty && !_done) {
      unawaited(_open(_cameraIndex));
    }
  }

  Future<void> _release(CameraController? controller) async {
    if (controller == null) return;
    _snapshotTimer?.cancel();
    try {
      if (controller.value.isStreamingImages) await controller.stopImageStream();
    } catch (_) {}
    await controller.dispose();
  }

  Future<void> _start() async {
    try {
      _cameras = await availableCameras();
    } catch (_) {
      if (mounted) setState(() => _problem = _CameraProblem.failed);
      return;
    }
    if (_cameras.isEmpty) {
      if (mounted) setState(() => _problem = _CameraProblem.noCamera);
      return;
    }
    final back = _cameras.indexWhere((c) => c.lensDirection == CameraLensDirection.back);
    await _open(back < 0 ? 0 : back);
  }

  Future<void> _open(int index) async {
    final old = _controller;
    _controller = null;
    if (mounted) setState(() {});
    await _release(old);

    final controller = CameraController(
      _cameras[index],
      // Medium is plenty for a QR held in front of the camera, and keeps
      // pure-Dart decoding fast on low-end phones.
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: kIsWeb
          ? null
          : switch (defaultTargetPlatform) {
              TargetPlatform.android => ImageFormatGroup.yuv420,
              TargetPlatform.iOS => ImageFormatGroup.bgra8888,
              _ => ImageFormatGroup.jpeg,
            },
    );
    try {
      await controller.initialize();
    } on CameraException catch (e) {
      await controller.dispose();
      if (!mounted) return;
      final denied = e.code.contains('Denied') || e.code.contains('denied') || e.code == 'permissionDenied';
      setState(() => _problem = denied ? _CameraProblem.denied : _CameraProblem.failed);
      return;
    } catch (_) {
      await controller.dispose();
      if (mounted) setState(() => _problem = _CameraProblem.failed);
      return;
    }
    if (!mounted || _done) {
      await controller.dispose();
      return;
    }
    setState(() {
      _cameraIndex = index;
      _controller = controller;
      _problem = _CameraProblem.none;
    });

    if (_isMobile && controller.supportsImageStreaming()) {
      await controller.startImageStream(_onFrame);
    } else {
      _snapshotTimer = Timer.periodic(const Duration(milliseconds: 900), (_) => unawaited(_snapshot(controller)));
    }
  }

  void _onFrame(CameraImage image) {
    if (_decoding || _done) return;
    final now = DateTime.now();
    if (now.difference(_lastFrameAt) < const Duration(milliseconds: 220)) return;
    _lastFrameAt = now;
    final plane = image.planes.first;
    final bgra = image.format.group == ImageFormatGroup.bgra8888;
    // The plugin reuses its buffers, so the isolate gets its own copy.
    final frame = QrFrame(
      bytes: Uint8List.fromList(plane.bytes),
      width: image.width,
      height: image.height,
      bytesPerRow: plane.bytesPerRow,
      bgra: bgra,
    );
    _decoding = true;
    unawaited(
      compute(decodeQrFromFrame, frame).then(_handleText, onError: (_) {}).whenComplete(() => _decoding = false),
    );
  }

  Future<void> _snapshot(CameraController controller) async {
    if (_decoding || _done || _pickingImage || !controller.value.isInitialized || controller.value.isTakingPicture) return;
    _decoding = true;
    try {
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      if (_done) return;
      _handleText(await compute(decodeQrFromImageBytes, bytes));
    } catch (_) {
      // A missed snapshot just waits for the next tick.
    } finally {
      _decoding = false;
    }
  }

  Future<void> _pickImage() async {
    final l10n = AppLocalizations.of(context)!;
    setState(() => _pickingImage = true);
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
      final bytes = result?.files.single.bytes;
      if (bytes == null || !mounted) return;
      final text = await compute(decodeQrFromImageBytes, bytes);
      if (!mounted) return;
      if (text == null) {
        _showMessage(l10n.qrNotFoundInImage);
        return;
      }
      if (!_handleText(text, alwaysWarn: true)) return;
    } catch (_) {
      if (mounted) _showMessage(l10n.qrNotFoundInImage);
    } finally {
      if (mounted) setState(() => _pickingImage = false);
    }
  }

  /// Pops with the group code when [text] holds one; returns whether it did.
  bool _handleText(String? text, {bool alwaysWarn = false}) {
    if (text == null || _done || !mounted) return false;
    final code = parseGroupCodeFromQr(text);
    if (code == null) {
      if (alwaysWarn || text != _lastForeignText) {
        _lastForeignText = text;
        _showMessage(AppLocalizations.of(context)!.qrNotGroupCode);
      }
      return false;
    }
    _done = true;
    _snapshotTimer?.cancel();
    unawaited(HapticFeedback.mediumImpact());
    Navigator.of(context).pop(code);
    return true;
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(l10n.scanQrTitle),
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          icon: const FaIcon(FontAwesomeIcons.xmark, size: 18),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          if (_cameras.length > 1)
            IconButton(
              tooltip: l10n.cameraSwitch,
              onPressed: _controller == null ? null : () => unawaited(_open((_cameraIndex + 1) % _cameras.length)),
              icon: const FaIcon(FontAwesomeIcons.cameraRotate, size: 18),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: _viewfinder(l10n)),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.scanQrHint,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    key: const Key('qr-scan-pick-image'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white54),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                    onPressed: _pickingImage ? null : () => unawaited(_pickImage()),
                    icon: const FaIcon(FontAwesomeIcons.image, size: 14),
                    label: Text(l10n.scanQrFromImage),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _viewfinder(AppLocalizations l10n) {
    if (_problem != _CameraProblem.none) {
      final text = switch (_problem) {
        _CameraProblem.noCamera => l10n.cameraNotFound,
        _CameraProblem.denied => l10n.cameraPermissionDenied,
        _ => l10n.cameraError,
      };
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const FaIcon(FontAwesomeIcons.qrcode, size: 40, color: Colors.white54),
              const SizedBox(height: 16),
              Text(text, key: const Key('qr-scan-problem'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
            ],
          ),
        ),
      );
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(child: CameraPreview(controller)),
        const IgnorePointer(child: CustomPaint(painter: _ScanFramePainter())),
      ],
    );
  }
}

/// Dims everything outside a centered square and outlines its corners, so
/// people know where to hold the code.
class _ScanFramePainter extends CustomPainter {
  const _ScanFramePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final side = (size.shortestSide * 0.68).clamp(160.0, 340.0);
    final rect = Rect.fromCenter(center: size.center(Offset.zero), width: side, height: side);
    final window = RRect.fromRectAndRadius(rect, const Radius.circular(22));

    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRRect(window)),
      Paint()..color = Colors.black.withValues(alpha: 0.45),
    );

    final corner = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    const arm = 34.0;
    const r = 22.0;
    for (final (dx, dy) in const [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0)]) {
      final cx = dx < 0 ? rect.left : rect.right;
      final cy = dy < 0 ? rect.top : rect.bottom;
      final path = Path()
        ..moveTo(cx, cy - dy * arm)
        ..lineTo(cx, cy - dy * r)
        ..arcToPoint(Offset(cx - dx * r, cy), radius: const Radius.circular(r), clockwise: dx * dy > 0)
        ..lineTo(cx - dx * arm, cy);
      canvas.drawPath(path, corner);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
