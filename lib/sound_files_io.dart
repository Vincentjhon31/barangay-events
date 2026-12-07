import 'dart:io';
import 'dart:typed_data';

Future<bool> fileExists(String path) => File(path).exists();

Future<void> writeFileBytes(String path, Uint8List bytes) async {
  // Write next to the target first, so a half-written download is never
  // mistaken for a finished one.
  final partial = File('$path.part');
  await partial.writeAsBytes(bytes, flush: true);
  await partial.rename(path);
}

Future<List<String>> listFileNames(String directory) async {
  final dir = Directory(directory);
  if (!await dir.exists()) return const [];
  return [
    await for (final entity in dir.list())
      if (entity is File) entity.uri.pathSegments.last,
  ];
}

Future<void> deleteFile(String path) => File(path).delete();
