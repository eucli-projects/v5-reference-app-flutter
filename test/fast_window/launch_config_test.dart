import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:v5_reference_app_flutter/fast_window/fs_atomic.dart';
import 'package:v5_reference_app_flutter/fast_window/launch_config.dart';

void main() {
  group('fs_atomic helpers', () {
    test('normalizeDirPath preserves Windows drive roots and POSIX root', () {
      expect(normalizeDirPath(r'C:\'), r'C:\');
      expect(normalizeDirPath('C:/'), 'C:/');
      expect(normalizeDirPath('/'), '/');
      expect(normalizeDirPath('/a/'), '/a');
      expect(normalizeDirPath(r'D:\Apps\Test\\'), r'D:\Apps\Test');
      expect(joinPath(r'C:\', 'user-data'), r'C:\user-data');
      expect(
        joinPath('/a/', 'user-data'),
        '/a${Platform.pathSeparator}user-data',
      );
    });
  });

  group('LaunchConfig', () {
    test('defaults to flat portable layout anchored to exeDir', () {
      final config = LaunchConfig.resolve(
        exeDir: r'D:\Apps\v5-reference-app-flutter',
        fileConfig: const LaunchConfig.empty(),
        env: const {},
        cliArgs: const [],
      );
      expect(config.hasOverrides, isFalse);
      expect(config.instance, isNull);
      expect(config.dataDirOverride, isNull);
      expect(config.defaultInstanceRoot, r'D:\Apps\v5-reference-app-flutter');
      expect(
        config.userDataDir,
        r'D:\Apps\v5-reference-app-flutter'
        '${Platform.pathSeparator}user-data',
      );
      expect(config.defaultUserDataDir, config.userDataDir);
      expect(
        config.desktopIdentifier('com.fastwindow.v5_reference_app_flutter'),
        'com.fastwindow.v5_reference_app_flutter',
      );
    });

    test('applies strict precedence CLI > Env > launch.local.json', () {
      final fileCfg = LaunchConfig.parseJson(
        '\uFEFF{"instance":"from-file","dataDir":"D:\\\\file-root"}',
      );
      final envWins = LaunchConfig.resolve(
        exeDir: r'D:\App',
        fileConfig: fileCfg,
        env: const {
          LaunchConfig.envInstance: 'from-env',
          LaunchConfig.envDataDir: r'D:\env-root',
        },
        cliArgs: const [],
      );
      expect(envWins.instance, 'from-env');
      expect(envWins.dataDirOverride, r'D:\env-root');
      expect(envWins.dataDirOverrideSource, LaunchOverrideSource.env);

      final cliWins = LaunchConfig.resolve(
        exeDir: r'D:\App',
        fileConfig: fileCfg,
        env: const {
          LaunchConfig.envInstance: 'from-env',
          LaunchConfig.envDataDir: r'D:\env-root',
        },
        cliArgs: const ['--instance', 'from-cli', '--data-dir=D:\\cli-root\\'],
      );
      expect(cliWins.instance, 'from-cli');
      expect(cliWins.dataDirOverride, r'D:\cli-root');
      expect(cliWins.dataDirOverrideSource, LaunchOverrideSource.cli);
      expect(cliWins.activeOverrides, hasLength(2));
      expect(
        cliWins.desktopIdentifier('com.fastwindow.v5_reference_app_flutter'),
        'com.fastwindow.v5_reference_app_flutter.from-cli',
      );
    });

    test(
      'loadFileFromDir handles missing file, valid BOM file, and rejects corrupt files',
      () {
        final tempDir = Directory.systemTemp.createTempSync('fw_launch_file_');
        addTearDown(() => tempDir.deleteSync(recursive: true));

        expect(
          LaunchConfig.loadFileFromDir(tempDir.path).hasOverrides,
          isFalse,
        );

        final cfgFile = File(
          joinPath(tempDir.path, LaunchConfig.launchConfigFileName),
        );
        cfgFile.writeAsStringSync(
          '\uFEFF{"instance":"qa-1","dataDir":"D:\\\\qa-dir"}',
        );
        final loaded = LaunchConfig.loadFileFromDir(tempDir.path);
        expect(loaded.instance, 'qa-1');
        expect(loaded.dataDirOverride, r'D:\qa-dir');

        cfgFile.writeAsStringSync('[1,2,3]');
        expect(
          () => LaunchConfig.loadFileFromDir(tempDir.path),
          throwsFormatException,
        );

        cfgFile.writeAsStringSync('{"instance":123}');
        expect(
          () => LaunchConfig.loadFileFromDir(tempDir.path),
          throwsFormatException,
        );

        cfgFile.writeAsStringSync('{"dataDir":false}');
        expect(
          () => LaunchConfig.loadFileFromDir(tempDir.path),
          throwsFormatException,
        );
      },
    );

    test(
      'singleInstanceStatePath isolates under dataDirOverride and falls back cleanly otherwise',
      () {
        final isolated = LaunchConfig.resolve(
          exeDir: r'D:\App',
          fileConfig: const LaunchConfig.empty(),
          env: const {},
          cliArgs: const [
            '--data-dir',
            r'D:\isolated-root',
            '--instance',
            'qa',
          ],
        );
        expect(
          isolated.singleInstanceStatePath(
            desktopIdentifier: 'com.fastwindow.v5_reference_app_flutter.qa',
            env: const {'LOCALAPPDATA': r'C:\Users\Test\AppData\Local'},
          ),
          r'D:\isolated-root'
          '${Platform.pathSeparator}single-instance.json',
        );

        final normal = LaunchConfig.resolve(
          exeDir: r'D:\App',
          fileConfig: const LaunchConfig.empty(),
          env: const {},
          cliArgs: const [],
        );
        final localAppDataPath = normal.singleInstanceStatePath(
          desktopIdentifier: 'com.fastwindow/bad:id',
          env: const {'LOCALAPPDATA': r'D:\LocalAppData'},
        );
        expect(localAppDataPath, contains('FastWindow'));
        expect(localAppDataPath, contains('com.fastwindow_bad_id'));

        final xdgPath = normal.singleInstanceStatePath(
          desktopIdentifier: 'com.fastwindow.app',
          env: const {'XDG_RUNTIME_DIR': '/run/user/1000'},
        );
        expect(xdgPath, contains('registered-apps'));

        final tempFallbackPath = normal.singleInstanceStatePath(
          desktopIdentifier: 'com.fastwindow.app',
          env: const {},
        );
        expect(tempFallbackPath, contains('fast-window-registered-apps'));
      },
    );

    test(
      'isAbsolutePathForPlatform validates Windows drive, UNC, and POSIX paths',
      () {
        expect(
          LaunchConfig.isAbsolutePathForPlatform(r'C:\data', isWindows: true),
          isTrue,
        );
        expect(
          LaunchConfig.isAbsolutePathForPlatform(
            r'\\server\share',
            isWindows: true,
          ),
          isTrue,
        );
        expect(
          LaunchConfig.isAbsolutePathForPlatform('/unix/path', isWindows: true),
          isFalse,
        );
        expect(
          LaunchConfig.isAbsolutePathForPlatform(
            '/unix/path',
            isWindows: false,
          ),
          isTrue,
        );
        expect(
          LaunchConfig.isAbsolutePathForPlatform(
            'relative/dir',
            isWindows: false,
          ),
          isFalse,
        );
      },
    );

    test(
      'fails fast on unknown JSON fields, missing CLI values, bad env vars, or relative dataDir',
      () {
        expect(
          () => LaunchConfig.parseJson('{"unknown":1}'),
          throwsFormatException,
        );
        expect(() => LaunchConfig.parseJson('{broken'), throwsFormatException);
        expect(
          () => LaunchConfig.resolve(
            exeDir: r'D:\App',
            fileConfig: const LaunchConfig.empty(),
            env: const {},
            cliArgs: const ['--instance'],
          ),
          throwsFormatException,
        );
        expect(
          () => LaunchConfig.resolve(
            exeDir: r'D:\App',
            fileConfig: const LaunchConfig.empty(),
            env: const {},
            cliArgs: const ['--data-dir'],
          ),
          throwsFormatException,
        );
        expect(
          () => LaunchConfig.resolve(
            exeDir: r'D:\App',
            fileConfig: const LaunchConfig.empty(),
            env: const {LaunchConfig.envInstance: '../escape'},
            cliArgs: const [],
          ),
          throwsFormatException,
        );
        expect(
          () => LaunchConfig.resolve(
            exeDir: r'D:\App',
            fileConfig: const LaunchConfig.empty(),
            env: const {LaunchConfig.envDataDir: 'relative/path'},
            cliArgs: const [],
          ),
          throwsFormatException,
        );
      },
    );
  });
}
