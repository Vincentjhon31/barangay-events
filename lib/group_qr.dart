import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:zxing2/qrcode.dart';

/// Group invite QR codes: what goes inside the code, reading a group code
/// back out of a scan, and decoding QR codes from camera frames or images
/// with pure Dart (zxing2), so the same scanner works on Android, Windows
/// and the web without a platform-specific barcode plugin.

/// Text stored in a group's invite QR. The prefix lets the scanner tell
/// our codes from any other QR; a generic phone scanner still shows the
/// code itself, which can then be typed into Join with a code.
const String groupQrPrefix = 'ECAL-GROUP:';

String groupQrPayload(String code) => '$groupQrPrefix${code.trim().toUpperCase()}';

final RegExp _prefixed = RegExp(r'ECAL-GROUP:\s*([A-Za-z0-9]{4,12})', caseSensitive: false);
final RegExp _queryParam = RegExp(r'[?&#]code=([A-Za-z0-9]{4,12})(?:[&#]|$)', caseSensitive: false);
final RegExp _bare = RegExp(r'^[A-Za-z0-9]{4,12}$');

/// The group code inside a scanned QR's [text], or null when it isn't
/// one of ours. Accepts our own payload, a link carrying `?code=`, or a
/// bare code (someone may have made their own QR from the plain code).
String? parseGroupCodeFromQr(String text) {
  final trimmed = text.trim();
  final match = _prefixed.firstMatch(trimmed) ?? _queryParam.firstMatch(trimmed);
  if (match != null) return match.group(1)!.toUpperCase();
  if (_bare.hasMatch(trimmed)) return trimmed.toUpperCase();
  return null;
}

/// A camera frame handed to [decodeQrFromFrame]: an 8-bit grayscale plane
/// (Android's Y plane), or 4-byte BGRA pixels (iOS), with its row stride.
class QrFrame {
  const QrFrame({
    required this.bytes,
    required this.width,
    required this.height,
    required this.bytesPerRow,
    this.bgra = false,
  });

  final Uint8List bytes;
  final int width;
  final int height;
  final int bytesPerRow;
  final bool bgra;
}

/// Decodes a QR code from a camera frame; null when none is found.
/// Top-level so it can run in a background isolate via `compute`.
String? decodeQrFromFrame(QrFrame frame) {
  final Int8List luminance;
  final int stride;
  if (frame.bgra) {
    luminance = Int8List(frame.width * frame.height);
    for (var y = 0; y < frame.height; y++) {
      final row = y * frame.bytesPerRow;
      for (var x = 0; x < frame.width; x++) {
        final i = row + x * 4;
        // BGRA: green-weighted average, like zxing's RGB source.
        luminance[y * frame.width + x] =
            ((frame.bytes[i + 2] + 2 * frame.bytes[i + 1] + frame.bytes[i]) >> 2);
      }
    }
    stride = frame.width;
  } else {
    luminance = Int8List.view(frame.bytes.buffer, frame.bytes.offsetInBytes, frame.bytes.length);
    stride = frame.bytesPerRow;
  }
  return _decodeLuminance(luminance, stride, frame.width, frame.height);
}

/// Decodes a QR code from an encoded picture (JPEG/PNG/WebP...), such as
/// a camera snapshot or a QR image someone sent; null when none is found.
/// Top-level so it can run in a background isolate via `compute`.
String? decodeQrFromImageBytes(Uint8List bytes) {
  img.Image? image;
  try {
    image = img.decodeImage(bytes);
  } catch (_) {
    // A broken or unsupported file can throw inside the decoder.
    return null;
  }
  if (image == null) return null;
  // Big photos only slow decoding down; a QR stays readable at this size.
  const maxSide = 1400;
  if (image.width > maxSide || image.height > maxSide) {
    image = image.width >= image.height
        ? img.copyResize(image, width: maxSide)
        : img.copyResize(image, height: maxSide);
  }
  final width = image.width;
  final height = image.height;
  final rgba = image.convert(format: img.Format.uint8, numChannels: 4).getBytes(order: img.ChannelOrder.rgba);
  final luminance = Int8List(width * height);
  for (var i = 0, p = 0; i < luminance.length; i++, p += 4) {
    final a = rgba[p + 3];
    final l = (rgba[p] + 2 * rgba[p + 1] + rgba[p + 2]) >> 2;
    // A transparent PNG background counts as white, not black.
    luminance[i] = (l * a + 255 * (255 - a)) ~/ 255;
  }
  return _decodeLuminance(luminance, width, width, height);
}

String? _decodeLuminance(Int8List data, int stride, int width, int height) {
  final source = _GrayLuminanceSource(data, stride, width, height);
  final candidates = <LuminanceSource>[source, InvertedLuminanceSource(source)];
  final reader = QRCodeReader();
  final hints = DecodeHints()..put(DecodeHintType.tryHarder);
  for (final candidate in candidates) {
    for (final bitmap in [
      BinaryBitmap(HybridBinarizer(candidate)),
      BinaryBitmap(GlobalHistogramBinarizer(candidate)),
    ]) {
      try {
        return reader.decode(bitmap, hints: hints).text;
      } catch (_) {
        // Not found with this binarizer; try the next one.
      }
    }
  }
  return null;
}

/// A grayscale buffer (with row stride, so a padded camera plane needs no
/// copy) as a zxing [LuminanceSource].
class _GrayLuminanceSource extends LuminanceSource {
  _GrayLuminanceSource(this._data, this._stride, int width, int height) : super(width, height);

  final Int8List _data;
  final int _stride;

  @override
  Int8List getRow(int y, Int8List? row) {
    if (row == null || row.length < width) row = Int8List(width);
    row.setRange(0, width, _data, y * _stride);
    return row;
  }

  @override
  Int8List getMatrix() {
    if (_stride == width) return Int8List.sublistView(_data, 0, width * height);
    final out = Int8List(width * height);
    for (var y = 0; y < height; y++) {
      out.setRange(y * width, (y + 1) * width, _data, y * _stride);
    }
    return out;
  }
}

/// A shareable PNG "invite card": the group's QR code with its name, its
/// code and a one-line how-to underneath, on white so any scanner (and a
/// dark-mode chat thread) reads it.
Future<Uint8List> renderGroupQrCard({
  required String groupName,
  required String code,
  required String instructions,
}) async {
  const width = 720.0;
  const padding = 48.0;
  const qrSize = width - padding * 2;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);

  TextPainter layout(String text, TextStyle style) => TextPainter(
        text: TextSpan(text: text, style: style),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        maxLines: 3,
        ellipsis: '…',
      )..layout(maxWidth: width - padding * 2);

  const ink = Color(0xFF1B2733);
  final name = layout(
    groupName,
    const TextStyle(fontFamily: 'Roboto', fontSize: 34, fontWeight: FontWeight.w700, color: ink),
  );
  final codeText = layout(
    code,
    const TextStyle(
      fontFamily: 'Roboto',
      fontSize: 44,
      fontWeight: FontWeight.w900,
      letterSpacing: 8,
      color: ink,
    ),
  );
  final howTo = layout(
    instructions,
    const TextStyle(fontFamily: 'Roboto', fontSize: 22, height: 1.35, color: Color(0xFF52606D)),
  );

  final height = padding + name.height + 28 + qrSize + 24 + codeText.height + 16 + howTo.height + padding;

  canvas.drawRect(Rect.fromLTWH(0, 0, width, height), Paint()..color = Colors.white);

  var y = padding;
  name.paint(canvas, Offset((width - name.width) / 2, y));
  y += name.height + 28;

  canvas.save();
  canvas.translate(padding, y);
  QrPainter(
    data: groupQrPayload(code),
    version: QrVersions.auto,
    errorCorrectionLevel: QrErrorCorrectLevel.M,
    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: ink),
    dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: ink),
  ).paint(canvas, const Size(qrSize, qrSize));
  canvas.restore();
  y += qrSize + 24;

  codeText.paint(canvas, Offset((width - codeText.width) / 2, y));
  y += codeText.height + 16;
  howTo.paint(canvas, Offset((width - howTo.width) / 2, y));

  final picture = recorder.endRecording();
  final image = await picture.toImage(width.round(), height.ceil());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}
