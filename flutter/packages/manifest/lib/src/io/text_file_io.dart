import 'dart:io';

/// Native file text helpers (dart:io).
Future<bool> textFileExists(String path) => File(path).exists();

Future<String?> readTextFile(String path) async {
  final file = File(path);
  if (!await file.exists()) return null;
  return file.readAsString();
}

/// Atomically replace [path] via a sibling `.tmp` write + rename.
///
/// A failed rename deletes the `.tmp` and leaves any prior file intact.
/// [beforeRename] is a test hook invoked after the `.tmp` is flushed.
Future<void> writeTextFile(
  String path,
  String contents, {
  Future<void> Function()? beforeFlush,
  Future<void> Function()? beforeRename,
}) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  final tmp = File('$path.tmp');
  try {
    final handle = await tmp.open(mode: FileMode.write);
    try {
      await handle.writeString(contents);
      final flushHook = beforeFlush;
      if (flushHook != null) await flushHook();
      await handle.flush();
    } finally {
      await handle.close();
    }
    final hook = beforeRename;
    if (hook != null) await hook();
    await tmp.rename(path);
  } catch (_) {
    if (await tmp.exists()) {
      await tmp.delete();
    }
    rethrow;
  }
}

Future<void> ensureDirectories(Iterable<String> paths) async {
  for (final path in paths) {
    await Directory(path).create(recursive: true);
  }
}
