import 'dart:typed_data';

Future<bool> fileExists(String path) async => false;

Future<void> writeFileBytes(String path, Uint8List bytes) async =>
    throw UnsupportedError('No notification sound files on the web');

Future<List<String>> listFileNames(String directory) async => const [];

Future<void> deleteFile(String path) async {}
