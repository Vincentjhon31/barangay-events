import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'l10n/app_localizations.dart';

/// Facebook-style photo collage: 1 photo fills the width, 2 sit side by
/// side, 3 are one tall + two stacked, 4 are a 2×2 grid, 5 are two on top
/// and three below. More than 5 shows the first 5 with "+N" on the last.
class AttachmentCollage extends StatelessWidget {
  const AttachmentCollage({super.key, required this.count, required this.tileBuilder});

  final int count;

  /// Builds tile [index]. [overflow] is how many photos are hidden behind
  /// it (non-zero only for the last visible tile).
  final Widget Function(BuildContext context, int index, int overflow) tileBuilder;

  static const double _gap = 3;
  static const double _maxHeight = 420;
  static const int _maxVisible = 5;

  static List<Rect> _layout(int n, double w) {
    const g = _gap;
    switch (n) {
      case 1:
        return [Rect.fromLTWH(0, 0, w, w * 0.75)];
      case 2:
        final cw = (w - g) / 2;
        return [Rect.fromLTWH(0, 0, cw, cw), Rect.fromLTWH(cw + g, 0, cw, cw)];
      case 3:
        final h = w * 0.75;
        final cw = (w - g) / 2;
        final rh = (h - g) / 2;
        return [
          Rect.fromLTWH(0, 0, cw, h),
          Rect.fromLTWH(cw + g, 0, cw, rh),
          Rect.fromLTWH(cw + g, rh + g, cw, rh),
        ];
      case 4:
        final cw = (w - g) / 2;
        final ch = cw * 0.8;
        return [
          Rect.fromLTWH(0, 0, cw, ch),
          Rect.fromLTWH(cw + g, 0, cw, ch),
          Rect.fromLTWH(0, ch + g, cw, ch),
          Rect.fromLTWH(cw + g, ch + g, cw, ch),
        ];
      default:
        final tw = (w - g) / 2;
        final th = tw * 0.85;
        final bw = (w - 2 * g) / 3;
        return [
          Rect.fromLTWH(0, 0, tw, th),
          Rect.fromLTWH(tw + g, 0, tw, th),
          Rect.fromLTWH(0, th + g, bw, bw),
          Rect.fromLTWH(bw + g, th + g, bw, bw),
          Rect.fromLTWH(2 * (bw + g), th + g, bw, bw),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final visible = count > _maxVisible ? _maxVisible : count;
    return LayoutBuilder(
      builder: (context, constraints) {
        var rects = _layout(visible, constraints.maxWidth);
        var height = rects.map((r) => r.bottom).reduce((a, b) => a > b ? a : b);
        // Wide screens (desktop/web) would otherwise make a very tall
        // collage — squash heights proportionally instead.
        if (height > _maxHeight) {
          final s = _maxHeight / height;
          rects = [for (final r in rects) Rect.fromLTWH(r.left, r.top * s, r.width, r.height * s)];
          height = _maxHeight;
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: height,
            child: Stack(
              children: [
                for (var i = 0; i < visible; i++)
                  Positioned.fromRect(
                    rect: rects[i],
                    child: tileBuilder(context, i, i == visible - 1 ? count - visible : 0),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Full-screen, swipeable photo gallery: pinch or double-tap to zoom,
/// swipe (or arrow keys / side buttons on web and desktop) to move between
/// photos. Shown from in-memory bytes only, never a Storage URL.
class AttachmentGalleryViewer extends StatefulWidget {
  const AttachmentGalleryViewer({
    super.key,
    required this.fileNames,
    required this.loadBytes,
    this.initialIndex = 0,
    this.initialBytes = const {},
  });

  final List<String> fileNames;
  final Future<Uint8List> Function(int index) loadBytes;
  final int initialIndex;

  /// Bytes already downloaded (e.g. for thumbnails), keyed by index.
  final Map<int, Uint8List> initialBytes;

  @override
  State<AttachmentGalleryViewer> createState() => _AttachmentGalleryViewerState();
}

class _AttachmentGalleryViewerState extends State<AttachmentGalleryViewer> {
  late final PageController _pageController = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;
  late final Map<int, Uint8List> _bytes = Map.of(widget.initialBytes);
  final Set<int> _loading = {};
  final Set<int> _failed = {};
  bool _zoomed = false;

  int get _count => widget.fileNames.length;

  @override
  void initState() {
    super.initState();
    _ensureLoaded(_index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  /// Loads [index] and its neighbours so a swipe never lands on a spinner.
  void _ensureLoaded(int index) {
    for (final i in [index, index - 1, index + 1]) {
      if (i < 0 || i >= _count || _bytes.containsKey(i) || _loading.contains(i)) continue;
      _loading.add(i);
      _failed.remove(i);
      unawaited(widget.loadBytes(i).then((bytes) {
        if (mounted) setState(() => _bytes[i] = bytes);
      }, onError: (_) {
        if (mounted) setState(() => _failed.add(i));
      }).whenComplete(() => _loading.remove(i)));
    }
  }

  void _goTo(int index) {
    if (index < 0 || index >= _count) return;
    unawaited(_pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final showArrows = _count > 1 && (kIsWeb || MediaQuery.sizeOf(context).width >= 600);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _goTo(_index - 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _goTo(_index + 1),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            elevation: 0,
            leading: IconButton(
              icon: const FaIcon(FontAwesomeIcons.xmark, size: 18),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_count > 1)
                  Text('${_index + 1} / $_count', style: const TextStyle(fontSize: 16)),
                Text(
                  widget.fileNames[_index],
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: _count > 1 ? 12 : 16,
                    color: _count > 1 ? Colors.white70 : Colors.white,
                  ),
                ),
              ],
            ),
          ),
          body: Stack(
            children: [
              PageView.builder(
                controller: _pageController,
                itemCount: _count,
                physics: _zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
                onPageChanged: (i) {
                  setState(() {
                    _index = i;
                    _zoomed = false;
                  });
                  _ensureLoaded(i);
                },
                itemBuilder: (context, i) => _ZoomablePhoto(
                  key: ValueKey(i),
                  bytes: _bytes[i],
                  failed: _failed.contains(i),
                  onZoomChanged: (zoomed) {
                    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
                  },
                ),
              ),
              if (showArrows && _index > 0)
                _ArrowButton(
                  alignment: Alignment.centerLeft,
                  icon: FontAwesomeIcons.chevronLeft,
                  onPressed: () => _goTo(_index - 1),
                ),
              if (showArrows && _index < _count - 1)
                _ArrowButton(
                  alignment: Alignment.centerRight,
                  icon: FontAwesomeIcons.chevronRight,
                  onPressed: () => _goTo(_index + 1),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArrowButton extends StatelessWidget {
  const _ArrowButton({required this.alignment, required this.icon, required this.onPressed});

  final Alignment alignment;
  final FaIconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: IconButton.filled(
          style: IconButton.styleFrom(backgroundColor: Colors.white24, foregroundColor: Colors.white),
          icon: FaIcon(icon, size: 16),
          onPressed: onPressed,
        ),
      ),
    );
  }
}

class _ZoomablePhoto extends StatefulWidget {
  const _ZoomablePhoto({super.key, required this.bytes, required this.failed, required this.onZoomChanged});

  final Uint8List? bytes;
  final bool failed;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomablePhoto> createState() => _ZoomablePhotoState();
}

class _ZoomablePhotoState extends State<_ZoomablePhoto> {
  final TransformationController _controller = TransformationController();
  Offset _doubleTapAt = Offset.zero;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final zoomed = _controller.value.getMaxScaleOnAxis() > 1.01;
      if (zoomed != _zoomed) {
        _zoomed = zoomed;
        widget.onZoomChanged(zoomed);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    if (_zoomed) {
      _controller.value = Matrix4.identity();
      return;
    }
    const s = 2.5;
    _controller.value = Matrix4.identity()
      ..setEntry(0, 0, s)
      ..setEntry(1, 1, s)
      ..setEntry(0, 3, -_doubleTapAt.dx * (s - 1))
      ..setEntry(1, 3, -_doubleTapAt.dy * (s - 1));
  }

  @override
  Widget build(BuildContext context) {
    final bytes = widget.bytes;
    if (bytes == null) {
      if (!widget.failed) {
        return const Center(child: CircularProgressIndicator(color: Colors.white));
      }
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const FaIcon(FontAwesomeIcons.image, color: Colors.white38, size: 40),
            const SizedBox(height: 12),
            Text(
              AppLocalizations.of(context)!.attachmentOpenError,
              style: const TextStyle(color: Colors.white70),
            ),
          ],
        ),
      );
    }
    return GestureDetector(
      onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
      onDoubleTap: _toggleZoom,
      child: InteractiveViewer(
        transformationController: _controller,
        minScale: 1,
        maxScale: 5,
        child: Center(child: Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true)),
      ),
    );
  }
}
