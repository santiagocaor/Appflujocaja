import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'backup_file_helper.dart';

bool get supportsBrowserFilePicker => true;

Future<BackupExportResult> exportJsonFile({
  required String fileName,
  required String jsonContent,
}) async {
  final parts = <JSAny>[jsonContent.toJS].toJS;
  final blob = web.Blob(
    parts,
    web.BlobPropertyBag(type: 'application/json;charset=utf-8'),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = fileName
    ..style.display = 'none';

  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);

  return BackupExportResult(fileName: fileName, downloadedInBrowser: true);
}

Future<String?> pickJsonFileContent() async {
  final completer = Completer<String?>();
  final input = web.document.createElement('input') as web.HTMLInputElement
    ..type = 'file'
    ..accept = '.json,application/json';

  input.onChange.listen((_) {
    final files = input.files;
    if (files == null || files.length == 0) {
      if (!completer.isCompleted) completer.complete(null);
      return;
    }
    final file = files.item(0);
    if (file == null) {
      if (!completer.isCompleted) completer.complete(null);
      return;
    }
    final reader = web.FileReader();
    reader.onLoadEnd.listen((_) {
      final result = reader.error != null ? null : reader.result;
      if (!completer.isCompleted) {
        completer.complete(result?.dartify()?.toString());
      }
    });
    reader.readAsText(file);
  });

  input.click();
  return completer.future;
}

Future<List<SavedBackupFileEntry>> listSavedBackupFiles() async =>
    const <SavedBackupFileEntry>[];

Future<String> readFileFromPath(String path) async {
  throw UnsupportedError('En Web usa el selector de archivos del navegador.');
}
