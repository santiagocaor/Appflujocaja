import 'backup_file_helper.dart';

bool get supportsBrowserFilePicker => false;

Future<BackupExportResult> exportJsonFile({
  required String fileName,
  required String jsonContent,
}) async {
  return BackupExportResult(fileName: fileName, downloadedInBrowser: false);
}

Future<String?> pickJsonFileContent() async => null;

Future<List<SavedBackupFileEntry>> listSavedBackupFiles() async =>
    const <SavedBackupFileEntry>[];

Future<String> readFileFromPath(String path) async {
  throw UnsupportedError('Lectura de archivos no soportada en esta plataforma.');
}
