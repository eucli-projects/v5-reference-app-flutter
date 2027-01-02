import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:v5_reference_app_flutter/app/app.dart';
import 'package:v5_reference_app_flutter/app/app_identity.dart';
import 'package:v5_reference_app_flutter/app/app_state.dart';
import 'package:v5_reference_app_flutter/app/theme_tokens.dart';
import 'package:v5_reference_app_flutter/fast_window/fs_atomic.dart';
import 'package:v5_reference_app_flutter/fast_window/launch_config.dart';
import 'package:v5_reference_app_flutter/fast_window/portable_storage.dart';

class _InMemoryStorage implements AppPreferencesStorage {
  final Map<String, String> values = {};
  int writeCount = 0;
  bool failWrites = false;

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<void> writeString(String key, String value) async {
    if (failWrites) throw const FileSystemException('disk full');
    writeCount++;
    values[key] = value;
  }
}

void main() {
  group('AppState', () {
    test(
      'persists theme, accent, and demo note into PortableSharedPreferencesStore and rolls back on write error',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('fw_app_state_');
        addTearDown(() => tempDir.deleteSync(recursive: true));

        final userData = joinPath(tempDir.path, 'user-data');
        SharedPreferencesStorePlatform.instance =
            PortableSharedPreferencesStore(userData);

        final first = AppState(storage: SharedPreferencesAppStorage());
        addTearDown(first.dispose);
        await first.load();
        expect(first.themeMode, ThemeMode.system);
        expect(first.accent, AppAccentPreset.indigo);
        expect(first.demoNote, isEmpty);

        await first.setThemeMode(ThemeMode.dark);
        await first.setAccent(AppAccentPreset.teal);
        await first.setDemoNote('  hello portable  ');

        SharedPreferencesStorePlatform.instance =
            PortableSharedPreferencesStore(userData);
        final second = AppState(storage: SharedPreferencesAppStorage());
        addTearDown(second.dispose);
        await second.load();
        expect(second.themeMode, ThemeMode.dark);
        expect(second.accent, AppAccentPreset.teal);
        expect(second.demoNote, 'hello portable');

        // Idempotency & write rollback
        final mem = _InMemoryStorage();
        final state = AppState(storage: mem);
        addTearDown(state.dispose);
        await state.setThemeMode(ThemeMode.light);
        expect(mem.writeCount, 1);
        await state.setThemeMode(ThemeMode.light);
        expect(mem.writeCount, 1);

        mem.failWrites = true;
        await expectLater(
          state.setThemeMode(ThemeMode.dark),
          throwsA(isA<FileSystemException>()),
        );
        expect(state.themeMode, ThemeMode.light);
      },
    );

    test('handles host shortcut commands and rejects unknown ones', () {
      final state = AppState(storage: _InMemoryStorage());
      addTearDown(state.dispose);
      expect(state.destination, AppDestination.overview);

      expect(state.handleCommand('open-settings'), isTrue);
      expect(state.destination, AppDestination.settings);
      expect(state.lastCommand, 'open-settings');

      expect(state.handleCommand('unknown-command'), isFalse);
      expect(state.destination, AppDestination.settings);
    });
  });

  group(
    'ReferenceApp responsive UI, draft preservation & Rule 4 override visibility',
    () {
      testWidgets(
        'uses NavigationRail on wide screens and NavigationBar with zero overflow on narrow 320px/360px screens',
        (tester) async {
          final state = AppState(storage: _InMemoryStorage());
          addTearDown(state.dispose);

          tester.view.physicalSize = const Size(1024, 720);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(ReferenceApp(state: state));
          expect(find.byKey(const Key('app-navigation-rail')), findsOneWidget);
          expect(find.byKey(const Key('app-navigation-bar')), findsNothing);
          expect(find.byKey(const Key('fw-override-badge')), findsNothing);
          expect(find.text('系统原生应用偏好目录'), findsOneWidget);

          // Direct NavigationRail tap to Settings
          await tester.tap(find.text('设置'));
          await tester.pumpAndSettle();
          expect(find.text('外观与运行设置'), findsOneWidget);
          expect(find.textContaining('原生移动运行模式'), findsOneWidget);

          // Narrow 320x568 mobile viewport: zero overflow on BOTH Overview & Settings!
          tester.view.physicalSize = const Size(320, 568);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('app-navigation-bar')), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.tap(find.text('深色'));
          await tester.pumpAndSettle();
          expect(state.themeMode, ThemeMode.dark);
          expect(tester.takeException(), isNull);

          await tester.tap(find.text('概览'));
          await tester.pumpAndSettle();
          expect(find.text('运行概览'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'preserves unsaved draft on unrelated AppState events, persists note, and renders overrides in badge + SettingsPage',
        (tester) async {
          final storage = _InMemoryStorage();
          final state = AppState(storage: storage);
          addTearDown(state.dispose);
          final overrideCfg = LaunchConfig.resolve(
            exeDir: r'D:\Prod\App',
            fileConfig: const LaunchConfig.empty(),
            env: const {},
            cliArgs: const [
              '--instance',
              'dev-qa',
              '--data-dir',
              r'D:\Scratch\qa',
            ],
          );
          final runtimeInfo = AppRuntimeInfo(
            modeSummary: 'Windows · FastWindow 宿主模式（default）',
            launchConfig: overrideCfg,
          );

          tester.view.physicalSize = const Size(1024, 760);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            ReferenceApp(state: state, runtimeInfo: runtimeInfo),
          );

          // Typing draft must NOT be wiped by unrelated AppState event (e.g. handleCommand)
          await tester.enterText(
            find.byKey(const Key('overview-demo-note-input')),
            'unsaved draft',
          );
          state.handleCommand('open-overview');
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('overview-last-command')),
            findsOneWidget,
          );
          final tf = tester.widget<TextField>(
            find.byKey(const Key('overview-demo-note-input')),
          );
          expect(tf.controller?.text, 'unsaved draft');

          // Save note -> saved feedback appears; typing clears feedback
          await tester.tap(find.byKey(const Key('overview-demo-note-save')));
          await tester.pumpAndSettle();
          expect(state.demoNote, 'unsaved draft');
          expect(
            find.byKey(const Key('overview-demo-note-saved')),
            findsOneWidget,
          );

          await tester.enterText(
            find.byKey(const Key('overview-demo-note-input')),
            'edited again',
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('overview-demo-note-saved')),
            findsNothing,
          );

          // Override badge visible and opens details dialog
          expect(find.byKey(const Key('fw-override-badge')), findsOneWidget);
          await tester.tap(find.byKey(const Key('fw-override-badge')));
          await tester.pumpAndSettle();
          expect(find.text('当前生效的非默认启动覆写'), findsOneWidget);
          expect(find.text('dev-qa'), findsOneWidget);
          await tester.tap(find.byKey(const Key('fw-override-dialog-close')));
          await tester.pumpAndSettle();

          // Settings page directly renders every active override item (Rule 4 parity)
          state.handleCommand('open-settings');
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('settings-override-instance')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('settings-override-dataDirOverride')),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const Key('settings-accent-teal')));
          await tester.pumpAndSettle();
          expect(state.accent, AppAccentPreset.teal);
        },
      );

      testWidgets(
        'dataDir-only override renders custom-dir badge label and default config hides badge',
        (tester) async {
          final state = AppState(storage: _InMemoryStorage());
          addTearDown(state.dispose);

          final dataOnlyCfg = LaunchConfig.resolve(
            exeDir: r'D:\Prod\App',
            fileConfig: const LaunchConfig.empty(),
            env: const {},
            cliArgs: const ['--data-dir', r'D:\CustomData'],
          );
          await tester.pumpWidget(
            ReferenceApp(
              state: state,
              runtimeInfo: AppRuntimeInfo(
                modeSummary: 'Windows · 独立托盘模式',
                launchConfig: dataOnlyCfg,
              ),
            ),
          );
          expect(find.text('自定义数据目录'), findsOneWidget);

          final defaultCfg = LaunchConfig.resolve(
            exeDir: r'D:\Prod\App',
            fileConfig: const LaunchConfig.empty(),
            env: const {},
            cliArgs: const [],
          );
          await tester.pumpWidget(
            ReferenceApp(
              state: state,
              runtimeInfo: AppRuntimeInfo(
                modeSummary: 'Windows · 独立托盘模式',
                launchConfig: defaultCfg,
              ),
            ),
          );
          expect(find.byKey(const Key('fw-override-badge')), findsNothing);
        },
      );
    },
  );
}
