import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:v5_reference_app_flutter/fast_window/fs_atomic.dart';
import 'package:v5_reference_app_flutter/fast_window/portable_storage.dart';

void main() {
  group('Portable storage (legacy + SharedPreferencesAsync + path_provider)', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('fw_portable_storage_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      'installPortableStorage routes path_provider, legacy SharedPreferences, and SharedPreferencesAsync into user-data/',
      () async {
        final userData =
            '${joinPath(tempDir.path, 'user-data')}${Platform.pathSeparator}';
        installPortableStorage(userData);

        final supportDir = await getApplicationSupportDirectory();
        expect(supportDir.path, normalizeDirPath(userData));

        final asyncPrefs = SharedPreferencesAsync();
        await asyncPrefs.setString('async.note', 'hello-async');
        await asyncPrefs.setInt('async.count', 42);
        await asyncPrefs.setDouble('async.ratio', 3.14);
        await asyncPrefs.setBool('async.enabled', true);
        await asyncPrefs.setStringList('async.tags', ['x', 'y']);

        expect(await asyncPrefs.getString('async.note'), 'hello-async');
        expect(await asyncPrefs.getInt('async.count'), 42);
        expect(await asyncPrefs.getDouble('async.ratio'), 3.14);
        expect(await asyncPrefs.getBool('async.enabled'), isTrue);
        final tags = await asyncPrefs.getStringList('async.tags');
        expect(tags, ['x', 'y']);
        tags!.add('mutated');
        expect(await asyncPrefs.getStringList('async.tags'), ['x', 'y']);

        expect(
          await asyncPrefs.getKeys(allowList: {'async.note', 'async.count'}),
          {'async.note', 'async.count'},
        );
        final subset = await asyncPrefs.getAll(allowList: {'async.note'});
        expect(subset, {'async.note': 'hello-async'});

        await asyncPrefs.clear(allowList: {'async.count'});
        expect(await asyncPrefs.getInt('async.count'), isNull);
        expect(await asyncPrefs.getString('async.note'), 'hello-async');

        // Re-install against same directory to verify disk persistence and zero .tmp leftovers.
        installPortableStorage(userData);
        final reloadedAsync = SharedPreferencesAsync();
        expect(await reloadedAsync.getString('async.note'), 'hello-async');
        expect(await reloadedAsync.getDouble('async.ratio'), 3.14);

        final entries = Directory(normalizeDirPath(userData)).listSync();
        expect(entries.where((e) => e.path.endsWith('.tmp')), isEmpty);
      },
    );

    test(
      'PortablePathProviderPlatform confines all 6 directories inside userDataDir',
      () async {
        final userData = joinPath(tempDir.path, 'user-data');
        final provider = PortablePathProviderPlatform(userData);

        final support = await provider.getApplicationSupportPath();
        final cache = await provider.getApplicationCachePath();
        final temp = await provider.getTemporaryPath();
        final docs = await provider.getApplicationDocumentsPath();
        final downloads = await provider.getDownloadsPath();
        final library = await provider.getLibraryPath();

        expect(support, userData);
        for (final sub in [cache, temp, docs, downloads, library]) {
          expect(sub, startsWith(userData));
          expect(Directory(sub!).existsSync(), isTrue);
        }
      },
    );

    test(
      'PortableSharedPreferencesStore handles types, prefix filtering, defensive copies, and clear()',
      () async {
        final userData = joinPath(tempDir.path, 'user-data');
        final store1 = PortableSharedPreferencesStore(userData);

        await store1.setValue('String', 'flutter.note', 'portable-value');
        await store1.setValue('Int', 'flutter.num', 7);
        await store1.setValue('Double', 'flutter.pi', 3.5);
        await store1.setValue('Bool', 'flutter.flag', true);
        await store1.setValue('StringList', 'flutter.tags', ['a', 'b']);
        await store1.setValue('String', 'custom.keep', 'untouched');

        final store2 = PortableSharedPreferencesStore(userData);
        final all = await store2.getAll();
        expect(all['flutter.note'], 'portable-value');
        expect(all['flutter.num'], 7);
        expect(all['flutter.pi'], 3.5);
        expect(all['flutter.flag'], isTrue);
        final list = all['flutter.tags'] as List<String>;
        list.add('mutated');
        expect((await store2.getAll())['flutter.tags'], ['a', 'b']);

        // ignore: deprecated_member_use
        final customOnly = await store2.getAllWithPrefix('custom.');
        expect(customOnly, {'custom.keep': 'untouched'});

        await store2.clear();
        expect(await store2.getAll(), isEmpty);
        // ignore: deprecated_member_use
        expect(await store2.getAllWithPrefix('custom.'), {
          'custom.keep': 'untouched',
        });

        // ignore: deprecated_member_use
        await store2.clearWithPrefix('custom.');
        // ignore: deprecated_member_use
        expect(await store2.getAllWithPrefix('custom.'), isEmpty);
      },
    );

    test(
      'quarantines corrupted or non-object shared_preferences.json with backup and recovers cleanly',
      () async {
        for (final payload in ['{broken-json', '[1, 2, 3]']) {
          final caseDir = Directory.systemTemp.createTempSync(
            'fw_corrupt_prefs_',
          );
          addTearDown(() => caseDir.deleteSync(recursive: true));

          final prefsFile = File(
            joinPath(caseDir.path, PortableSharedPreferencesStore.fileName),
          );
          prefsFile.writeAsStringSync(payload);

          final store = PortableSharedPreferencesStore(caseDir.path);
          expect(await store.getAll(), isEmpty);

          final backups = caseDir
              .listSync()
              .where(
                (e) => e.path.contains('.corrupt.') && e.path.endsWith('.bak'),
              )
              .toList();
          expect(backups, hasLength(1));

          await store.setValue('String', 'flutter.recovered', 'ok');
          expect(
            (await PortableSharedPreferencesStore(
              caseDir.path,
            ).getAll())['flutter.recovered'],
            'ok',
          );
        }
      },
    );
  });
}
