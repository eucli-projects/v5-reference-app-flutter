import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:v5_reference_app_flutter/app/app_identity.dart';
import 'package:v5_reference_app_flutter/app/app_state.dart';
import 'package:v5_reference_app_flutter/fast_window/fw_shell_channel.dart';
import 'package:v5_reference_app_flutter/fast_window/launch_config.dart';

void main() {
  group('Cross-file SSOT contract', () {
    test(
      'fw-app.json matches Dart identity, commands, Win32 shell, CMake, mobile manifests and isolation verifier',
      () {
        final fwAppRaw = File('fw-app.json').readAsStringSync();
        final fwApp = jsonDecode(fwAppRaw) as Map<String, dynamic>;
        final pkg = fwApp['package'] as Map<String, dynamic>;
        final commands = (fwApp['commands'] as List<dynamic>)
            .cast<Map<String, dynamic>>();

        // 1. App ID & Display Name SSOT
        expect(fwApp['id'], AppIdentity.appId);
        expect(fwApp['name'], AppIdentity.appName);

        // 2. Host shortcut commands SSOT (exact IDs, titles & order)
        expect(
          commands.map((c) => (c['id'], c['title'])).toList(),
          AppDestination.values
              .map((d) => (d.commandId, d.commandTitle))
              .toList(),
        );

        // 3. Windows CMake BINARY_NAME & executable match fw-app.json
        final cmake = File('windows/CMakeLists.txt').readAsStringSync();
        final binMatch = RegExp(
          r'set\(BINARY_NAME\s+"([^"]+)"\)',
        ).firstMatch(cmake);
        expect(binMatch, isNotNull);
        final binaryName = binMatch!.group(1)!;
        expect(pkg['windowsExecutable'], '$binaryName.exe');
        expect(cmake, contains('set(CMAKE_DISABLE_FIND_PACKAGE_JNI TRUE)'));
        expect(cmake, contains('PATTERN "native_assets.json" EXCLUDE'));

        // 4. Win32 native channel & title match Dart SSOT
        final fwShellCpp = File(
          'windows/runner/fw_shell.cpp',
        ).readAsStringSync();
        expect(fwShellCpp, contains('"${WindowsFwWindowDriver.channelName}"'));
        expect(
          WindowsFwWindowDriver.channelName,
          '${AppIdentity.baseDesktopIdentifier}/shell',
        );
        final mainCpp = File('windows/runner/main.cpp').readAsStringSync();
        expect(mainCpp, contains('L"${AppIdentity.appName}"'));

        final runnerRc = File('windows/runner/Runner.rc').readAsStringSync();
        expect(
          runnerRc,
          contains('VALUE "FileDescription", "${AppIdentity.appName}"'),
        );
        expect(
          runnerRc,
          contains('VALUE "ProductName", "${AppIdentity.appName}"'),
        );

        // 5. Android & iOS display names match AppIdentity.appName
        final androidManifest = File(
          'android/app/src/main/AndroidManifest.xml',
        ).readAsStringSync();
        expect(
          androidManifest,
          contains('android:label="${AppIdentity.appName}"'),
        );
        final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
        expect(infoPlist, contains('<string>${AppIdentity.appName}</string>'));

        // 6. Real-instance isolation verifier matches AppIdentity & LaunchConfig env vars
        final isolationScript = File(
          '.dev-tools/general-verification-tools/verify-app-isolation/run.mjs',
        ).readAsStringSync();
        expect(isolationScript, contains("APP_ID = '${AppIdentity.appId}'"));
        expect(isolationScript, contains("APP_EXE_NAME = '$binaryName.exe'"));
        expect(
          isolationScript,
          contains("ENV_INSTANCE = '${LaunchConfig.envInstance}'"),
        );
        expect(
          isolationScript,
          contains("ENV_DATA_DIR = '${LaunchConfig.envDataDir}'"),
        );
      },
    );
  });
}
