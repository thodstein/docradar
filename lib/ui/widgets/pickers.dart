import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

import '../../core/platform/app_paths_resolver.dart';

/// Picks one or several files through the native dialog and returns local
/// [File] handles. Files that only exist as content URIs are copied into the
/// app's cache folder; callers must delete [temporary] copies after use.
class PickedFiles {
  const PickedFiles(this.files, {this.temporary = const []});
  final List<File> files;
  final List<File> temporary;

  Future<void> disposeTemporary() async {
    for (final f in temporary) {
      try {
        if (f.existsSync()) await f.delete();
      } catch (_) {}
    }
  }
}

Future<PickedFiles> pickFilesInteractive({
  String dialogTitle = 'Выберите файлы',
}) async {
  final picked = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const [
      'pdf',
      'jpg',
      'jpeg',
      'png',
      'webp',
      'heic',
      'heif',
      'bmp',
      'tif',
      'tiff',
      'txt',
      'csv',
      'doc',
      'docx',
      'xls',
      'xlsx',
      'eml',
      'sig',
      'p7s',
    ],
    dialogTitle: dialogTitle,
  );
  final files = <File>[];
  final temp = <File>[];
  for (final f in picked) {
    final path = f.path;
    if (path != null && File(path).existsSync()) {
      files.add(File(path));
      continue;
    }
    try {
      final dir = Directory(
        p.join(AppPathsResolver.tempRoot.path, 'docradar_pick'),
      );
      dir.createSync(recursive: true);
      final safe = f.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final tmp = File(
        p.join(dir.path, '${DateTime.now().microsecondsSinceEpoch}_$safe'),
      );
      await tmp.writeAsBytes(await f.readAsBytes(), flush: true);
      files.add(tmp);
      temp.add(tmp);
    } catch (_) {}
  }
  return PickedFiles(files, temporary: temp);
}

/// Saves bytes to a user-chosen location using the native save dialog.
/// Returns true when the file was written, false when the user cancelled.
Future<bool> saveBytesInteractive({
  required String fileName,
  required Uint8List bytes,
  String mimeType = 'application/octet-stream',
  String dialogTitle = 'Сохранить файл',
}) async {
  try {
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: mimeType,
      dialogTitle: dialogTitle,
    );
    if (uri == null) return false;
    if (uri.scheme == 'file') {
      final f = File(uri.toFilePath());
      if (!f.existsSync() || (f.lengthSync() == 0 && bytes.isNotEmpty)) {
        await f.writeAsBytes(bytes, flush: true);
      }
    }
    return true;
  } catch (_) {
    return false;
  }
}

/// Picks a single file and returns it as bytes (used for XLSX/CSV import and
/// backup files that are then copied into the vault folder).
Future<(String, Uint8List)?> pickAndReadFile({
  String dialogTitle = 'Выберите файл',
  List<String>? allowedExtensions,
  FileType type = FileType.any,
}) async {
  final picked = await FilePicker.pickFile(
    dialogTitle: dialogTitle,
    type: type,
    allowedExtensions: allowedExtensions,
  );
  if (picked == null) return null;
  final f = picked;
  try {
    return (f.name, await f.readAsBytes());
  } catch (_) {
    final path = f.path;
    if (path != null) {
      final file = File(path);
      if (file.existsSync()) return (f.name, await file.readAsBytes());
    }
    return null;
  }
}

/// Writes picked/read bytes to a scratch file so services operating on [File]
/// (backup restore, etc.) can consume it. Caller deletes the file.
Future<File> writeScratchFile(String name, Uint8List bytes) async {
  final dir = Directory(
    p.join(AppPathsResolver.tempRoot.path, 'docradar_pick'),
  );
  dir.createSync(recursive: true);
  final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  final tmp = File(
    p.join(dir.path, '${DateTime.now().microsecondsSinceEpoch}_$safe'),
  );
  await tmp.writeAsBytes(bytes, flush: true);
  return tmp;
}
