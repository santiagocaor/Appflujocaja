import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'backup_file_helper.dart';

bool get supportsBrowserFilePicker => false;

Future<Directory?> _resolveBackupsDir() async {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return null;
  }
  try {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(
      '${docs.path}${Platform.pathSeparator}AppFlujocajaBackups',
    );
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  } on MissingPluginException {
    return null;
  } catch (_) {
    return null;
  }
}

Future<BackupExportResult> exportJsonFile({
  required String fileName,
  required String jsonContent,
}) async {
  final dir = await _resolveBackupsDir();
  if (dir == null) {
    return BackupExportResult(fileName: fileName, downloadedInBrowser: false);
  }

  final filePath = '${dir.path}${Platform.pathSeparator}$fileName';
  final file = File(filePath);
  await file.writeAsString(jsonContent, flush: true);

  return BackupExportResult(
    fileName: fileName,
    downloadedInBrowser: false,
    savedFilePath: filePath,
  );
}

Future<String?> pickJsonFileContent() async => null;

Future<List<SavedBackupFileEntry>> listSavedBackupFiles() async {
  final dir = await _resolveBackupsDir();
  if (dir == null || !dir.existsSync()) {
    return const <SavedBackupFileEntry>[];
  }

  final entries = <SavedBackupFileEntry>[];
  await for (final entity in dir.list()) {
    if (entity is File && entity.path.toLowerCase().endsWith('.json')) {
      final stat = await entity.stat();
      final name = entity.uri.pathSegments.isNotEmpty
          ? entity.uri.pathSegments.last
          : entity.path;
      entries.add(
        SavedBackupFileEntry(
          name: name,
          path: entity.path,
          modifiedAt: stat.modified,
        ),
      );
    }
  }
  entries.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
  return entries;
}

Future<String> readFileFromPath(String path) async {
  final file = File(path.trim());
  if (!file.existsSync()) {
    throw const FileSystemException('El archivo especificado no existe.');
  }
  return file.readAsString();
}
