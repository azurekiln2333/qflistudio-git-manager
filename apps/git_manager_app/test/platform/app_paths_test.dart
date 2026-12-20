import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:git_manager_app/platform/app_paths.dart';

void main() {
  group('AppPaths', () {
    late Directory sandbox;

    setUp(() {
      sandbox = Directory.systemTemp.createTempSync('app_paths_test_');
    });

    tearDown(() {
      if (sandbox.existsSync()) {
        sandbox.deleteSync(recursive: true);
      }
    });

    test('derives tools directory and registry file from the support root', () {
      final paths = AppPaths.forSupportDirectory(sandbox);

      expect(paths.supportDirectory.path, sandbox.path);
      expect(
        paths.toolDirectory.path,
        '${sandbox.path}${Platform.pathSeparator}${AppPaths.toolsFolderName}',
      );
      expect(paths.registryFile.path, endsWith(AppPaths.registryFileName));
    });

    test('tolerates a trailing separator in the support root', () {
      final paths = AppPaths.forSupportDirectory(
        Directory('${sandbox.path}${Platform.pathSeparator}'),
      );

      expect(
        paths.toolDirectory.path,
        '${sandbox.path}${Platform.pathSeparator}${AppPaths.toolsFolderName}',
      );
    });

    test('ensureCreated creates both directories', () async {
      final paths = AppPaths.forSupportDirectory(
        Directory('${sandbox.path}${Platform.pathSeparator}nested'),
      );

      await paths.ensureCreated();

      expect(paths.supportDirectory.existsSync(), isTrue);
      expect(paths.toolDirectory.existsSync(), isTrue);
    });

    test('ensureCreated is idempotent', () async {
      final paths = AppPaths.forSupportDirectory(sandbox);

      await paths.ensureCreated();
      await paths.ensureCreated();

      expect(paths.toolDirectory.existsSync(), isTrue);
    });
  });
}
