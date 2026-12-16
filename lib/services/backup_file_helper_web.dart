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
  // Diferir la revocación del Blob URL para evitar cancelar descargas en Safari/WebKit.
  Timer(const Duration(seconds: 5), () => web.URL.revokeObjectURL(url));

  return BackupExportResult(fileName: fileName, downloadedInBrowser: true);
}

Future<String?> pickJsonFileContent() async {
  final completer = Completer<String?>();
  final input = web.document.createElement('input') as web.HTMLInputElement
    ..type = 'file'
    ..accept = '.json,application/json';

  StreamSubscription<web.Event>? changeSub;
  StreamSubscription<web.Event>? cancelSub;
  StreamSubscription<web.Event>? focusSub;
  Timer? focusFallbackTimer;

  void finish(String? value) {
    focusFallbackTimer?.cancel();
    changeSub?.cancel();
    cancelSub?.cancel();
    focusSub?.cancel();
    input.remove();
    if (!completer.isCompleted) {
      completer.complete(value);
    }
  }

  changeSub = input.onChange.listen((_) {
    focusFallbackTimer?.cancel();
    final files = input.files;
    if (files == null || files.length == 0) {
      finish(null);
      return;
    }
    final file = files.item(0);
    if (file == null) {
      finish(null);
      return;
    }
    final reader = web.FileReader();
    reader.onLoadEnd.listen((_) {
      final result = reader.error != null ? null : reader.result;
      finish(result?.dartify()?.toString());
    });
    reader.readAsText(file);
  });

  cancelSub = const web.EventStreamProvider<web.Event>('cancel')
      .forElement(input)
      .listen((_) => finish(null));

  // Fallback para navegadores sin evento 'cancel' en <input type="file">
  focusSub = const web.EventStreamProvider<web.Event>('focus')
      .forTarget(web.window)
      .listen((_) {
    focusFallbackTimer?.cancel();
    focusFallbackTimer = Timer(const Duration(milliseconds: 400), () {
      final files = input.files;
      if (files == null || files.length == 0) {
        finish(null);
      }
    });
  });

  input.click();
  return completer.future;
}

Future<List<SavedBackupFileEntry>> listSavedBackupFiles() async =>
    const <SavedBackupFileEntry>[];

Future<String> readFileFromPath(String path) async {
  throw UnsupportedError('En Web usa el selector de archivos del navegador.');
}
