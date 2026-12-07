import 'dart:typed_data';

import 'package:eCalendar/event_store.dart';
import 'package:eCalendar/group_qr.dart';
import 'package:eCalendar/join_group_page.dart';
import 'package:eCalendar/l10n/app_localizations.dart';
import 'package:eCalendar/qr_scan_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

/// Draws [text] as a QR code: dark modules on white, [scale] pixels per
/// module, with a quiet zone, placed at ([offsetX], [offsetY]) inside a
/// larger grey "photo" so the decoder has to find it.
img.Image _qrPicture(String text, {int scale = 6, int offsetX = 40, int offsetY = 60}) {
  final matrix = Encoder.encode(text, ErrorCorrectionLevel.m).matrix!;
  final side = (matrix.width + 8) * scale;
  final image = img.Image(width: side + offsetX * 2, height: side + offsetY * 2);
  img.fill(image, color: img.ColorRgb8(150, 150, 150));
  img.fillRect(image,
      x1: offsetX, y1: offsetY, x2: offsetX + side, y2: offsetY + side, color: img.ColorRgb8(255, 255, 255));
  for (var x = 0; x < matrix.width; x++) {
    for (var y = 0; y < matrix.height; y++) {
      if (matrix.get(x, y) != 1) continue;
      final left = offsetX + (x + 4) * scale;
      final top = offsetY + (y + 4) * scale;
      img.fillRect(image,
          x1: left, y1: top, x2: left + scale - 1, y2: top + scale - 1, color: img.ColorRgb8(27, 39, 51));
    }
  }
  return image;
}

void main() {
  group('parseGroupCodeFromQr', () {
    test('reads our own invite payload', () {
      expect(parseGroupCodeFromQr(groupQrPayload('a1b2c3')), 'A1B2C3');
      expect(parseGroupCodeFromQr('  ECAL-GROUP: qxk2p9 '), 'QXK2P9');
    });

    test('reads a bare code or a link with ?code=', () {
      expect(parseGroupCodeFromQr('council'), 'COUNCIL');
      expect(parseGroupCodeFromQr('https://example.org/join?code=AB12CD'), 'AB12CD');
      expect(parseGroupCodeFromQr('https://example.org/join?x=1&code=AB12CD&y=2'), 'AB12CD');
    });

    test('ignores QR codes that are not group invites', () {
      expect(parseGroupCodeFromQr('https://example.org/menu'), isNull);
      expect(parseGroupCodeFromQr('WIFI:S:Office;T:WPA;P:secret;;'), isNull);
      expect(parseGroupCodeFromQr('hello world'), isNull);
      expect(parseGroupCodeFromQr(''), isNull);
    });
  });

  group('decoding', () {
    test('finds the invite QR inside a PNG and a JPEG photo', () {
      final picture = _qrPicture(groupQrPayload('A1B2C3'));
      expect(decodeQrFromImageBytes(Uint8List.fromList(img.encodePng(picture))), 'ECAL-GROUP:A1B2C3');
      expect(decodeQrFromImageBytes(Uint8List.fromList(img.encodeJpg(picture, quality: 70))), 'ECAL-GROUP:A1B2C3');
    });

    test('reads a light-on-dark (inverted) QR too', () {
      final picture = img.invert(_qrPicture(groupQrPayload('ZZ9911')));
      expect(decodeQrFromImageBytes(Uint8List.fromList(img.encodePng(picture))), 'ECAL-GROUP:ZZ9911');
    });

    test('returns null for a picture without a QR code', () {
      final blank = img.Image(width: 200, height: 160);
      img.fill(blank, color: img.ColorRgb8(240, 240, 240));
      expect(decodeQrFromImageBytes(Uint8List.fromList(img.encodePng(blank))), isNull);
      expect(decodeQrFromImageBytes(Uint8List.fromList([1, 2, 3])), isNull);
    });

    test('decodes a padded grayscale camera plane (Android Y plane)', () {
      final picture = _qrPicture(groupQrPayload('C0FFEE'), scale: 4);
      const padding = 32; // row stride wider than the image, as on many phones
      final stride = picture.width + padding;
      final plane = Uint8List(stride * picture.height);
      for (final pixel in picture) {
        plane[pixel.y * stride + pixel.x] = pixel.r.toInt();
      }
      final frame = QrFrame(bytes: plane, width: picture.width, height: picture.height, bytesPerRow: stride);
      expect(decodeQrFromFrame(frame), 'ECAL-GROUP:C0FFEE');
    });

    test('decodes a BGRA camera frame (iOS)', () {
      final picture = _qrPicture(groupQrPayload('BEEF42'), scale: 4);
      final bytes = Uint8List(picture.width * picture.height * 4);
      for (final pixel in picture) {
        final i = (pixel.y * picture.width + pixel.x) * 4;
        bytes[i] = pixel.b.toInt();
        bytes[i + 1] = pixel.g.toInt();
        bytes[i + 2] = pixel.r.toInt();
        bytes[i + 3] = 255;
      }
      final frame = QrFrame(
        bytes: bytes,
        width: picture.width,
        height: picture.height,
        bytesPerRow: picture.width * 4,
        bgra: true,
      );
      expect(decodeQrFromFrame(frame), 'ECAL-GROUP:BEEF42');
    });
  });

  testWidgets('the shareable invite card holds a QR that scans back to the code', (tester) async {
    late Uint8List png;
    await tester.runAsync(() async {
      png = await renderGroupQrCard(
        groupName: 'Barangay Council',
        code: 'A1B2C3',
        instructions: 'Scan in eBongabong Calendar',
      );
    });
    expect(png.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]); // PNG signature
    expect(parseGroupCodeFromQr(decodeQrFromImageBytes(png)!), 'A1B2C3');
  });

  testWidgets('Scan QR code on Join with a code joins with the scanned code', (tester) async {
    final original = scanGroupQrCode;
    addTearDown(() => scanGroupQrCode = original);
    var scans = 0;
    scanGroupQrCode = (_) async {
      scans++;
      return 'COUNCIL';
    };

    GroupJoinResult? popped;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              popped = await Navigator.of(context).push<GroupJoinResult>(
                MaterialPageRoute(builder: (_) => JoinGroupPage(eventRepository: MemoryEventRepository.seeded())),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Scan QR code'), findsOneWidget);
    await tester.tap(find.byKey(const Key('join-group-scan-qr')));
    await tester.pumpAndSettle();

    expect(scans, 1);
    expect(popped?.group.name, 'Barangay Council');
    expect(popped?.status, GroupJoinStatus.pending);
  });

  testWidgets('the scanner explains when there is no camera, and still offers a QR image', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: QrScanPage(),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();

    expect(find.byKey(const Key('qr-scan-problem')), findsOneWidget);
    expect(find.byKey(const Key('qr-scan-pick-image')), findsOneWidget);
  });
}
