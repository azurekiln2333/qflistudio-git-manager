import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Resolves the on-disk locations the desktop shell needs.
///
/// Everything the app writes lives under a single support directory so an
/// uninstall or a user reset only has to remove one folder. That folder also
/// hosts the app-managed tool directory used by installers, which keeps an
/// installer-provided Git binary out of the system `PATH` and out of the
/// repository checkout.
class AppPaths {
  const AppPaths({
    required this.supportDirectory,
    required this.toolDirectory,
    required this.registryFile,
  });

  static const String applicationFolderName = 'git_manager';
  static const String toolsFolderName = 'tools';
  static const String registryFileName = 'repositories.json';

  /// Root of the app-managed storage (configuration, registry, credentials
  /// metadata). Created on demand.
  final Directory supportDirectory;

  /// Isolated directory where official toolchains are unpacked.
  final Directory toolDirectory;

  /// JSON document holding the known repositories and the active selection.
  final File registryFile;

  static AppPaths forSupportDirectory(Directory supportDirectory) {
    final toolDirectory = Directory(_join(supportDirectory.path, toolsFolderName));
    return AppPaths(
      supportDirectory: supportDirectory,
      toolDirectory: toolDirectory,
      registryFile: File(_join(supportDirectory.path, registryFileName)),
    );
  }

  /// Resolves the platform support directory through `path_provider`.
  static Future<AppPaths> resolve() async {
    final base = await getApplicationSupportDirectory();
    return forSupportDirectory(
      Directory(_join(base.path, applicationFolderName)),
    );
  }

  /// Ensures the support and tool directories exist before they are used.
  Future<void> ensureCreated() async {
    await supportDirectory.create(recursive: true);
    await toolDirectory.create(recursive: true);
  }
}

String _join(String base, String name) {
  if (base.isEmpty) {
    return name;
  }
  final trimmed = base.replaceAll(RegExp(r'[\\/]+$'), '');
  return '$trimmed${Platform.pathSeparator}$name';
}
