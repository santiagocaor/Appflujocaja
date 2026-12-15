import 'backup_file_helper_stub.dart'
    if (dart.library.js_interop) 'backup_file_helper_web.dart'
    if (dart.library.io) 'backup_file_helper_io.dart'
    as impl;

class BackupExportResult {
  const BackupExportResult({
    required this.fileName,
    required this.downloadedInBrowser,
    this.savedFilePath,
  });

  final String fileName;
  final bool downloadedInBrowser;
  final String? savedFilePath;
}

class SavedBackupFileEntry {
  const SavedBackupFileEntry({
    required this.name,
    required this.path,
    required this.modifiedAt,
  });

  final String name;
  final String path;
  final DateTime modifiedAt;
}

/// Adaptador multiplataforma para exportar y leer archivos de respaldo `.json`.
class BackupFileHelper {
  const BackupFileHelper._();

  /// Indica si la plataforma soporta selector nativo de archivo desde el navegador.
  static bool get supportsBrowserFilePicker => impl.supportsBrowserFilePicker;

  /// Exporta el contenido JSON:
  /// - Web: dispara la descarga directa del archivo `.json` en el navegador.
  /// - Desktop/Mobile: guarda el archivo en la carpeta de respaldos de Documentos.
  static Future<BackupExportResult> exportJsonFile({
    required String fileName,
    required String jsonContent,
  }) => impl.exportJsonFile(fileName: fileName, jsonContent: jsonContent);

  /// En Web, abre el selector de archivo `.json` del navegador y devuelve el texto leído.
  static Future<String?> pickJsonFileContent() => impl.pickJsonFileContent();

  /// En Desktop/Mobile, lista los respaldos `.json` guardados en la carpeta de Documentos.
  static Future<List<SavedBackupFileEntry>> listSavedBackupFiles() =>
      impl.listSavedBackupFiles();

  /// En Desktop/Mobile, lee un archivo `.json` desde su ruta local.
  static Future<String> readFileFromPath(String path) =>
      impl.readFileFromPath(path);
}
