import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:v5_reference_app_flutter/fast_window/fs_atomic.dart';
import 'package:v5_reference_app_flutter/fast_window/fw_args.dart';
import 'package:v5_reference_app_flutter/fast_window/window_bounds.dart';

void main() {
  group('WindowBounds & resolveStartupBounds', () {
    test('rejects offscreen sentinel coordinates and too-small sizes', () {
      expect(
        const WindowBounds(
          x: -10000,
          y: -10000,
          width: 800,
          height: 600,
        ).isValid,
        isFalse,
      );
      expect(
        const WindowBounds(x: 100, y: 100, width: 200, height: 600).isValid,
        isFalse,
      );
      expect(
        const WindowBounds(x: 100, y: 100, width: 800, height: 600).isValid,
        isTrue,
      );
    });

    test(
      'prefers external host args over persisted bounds and supports partial bounds',
      () {
        const persisted = PersistedWindowBounds(
          x: 50,
          y: 60,
          width: 900,
          height: 700,
          maximized: true,
        );
        const fullArgs = FwArgs(
          launched: true,
          action: 'show',
          mode: 'default',
          x: 200,
          y: 120,
          width: 1000,
          height: 680,
        );
        final fullPlan = resolveStartupBounds(
          args: fullArgs,
          persisted: persisted,
          monitors: const [MonitorRect(x: 0, y: 0, width: 1920, height: 1080)],
        );
        expect(
          fullPlan.completeBounds,
          const WindowBounds(x: 200, y: 120, width: 1000, height: 680),
        );
        expect(fullPlan.maximize, isFalse);

        // Partial external x/y merges with persisted width/height
        const partialPosArgs = FwArgs(
          launched: true,
          action: 'show',
          mode: 'default',
          x: 300,
          y: 150,
        );
        final mergedPlan = resolveStartupBounds(
          args: partialPosArgs,
          persisted: persisted,
          monitors: const [MonitorRect(x: 0, y: 0, width: 1920, height: 1080)],
        );
        expect(
          mergedPlan.completeBounds,
          const WindowBounds(x: 300, y: 150, width: 900, height: 700),
        );
        expect(mergedPlan.maximize, isFalse);

        // Partial with no persisted bounds reports hasPartialBounds
        final partialOnly = resolveStartupBounds(
          args: partialPosArgs,
          persisted: null,
          monitors: const [],
        );
        expect(partialOnly.completeBounds, isNull);
        expect(partialOnly.hasPartialBounds, isTrue);

        // Preserves maximized: true when no external args provided
        final maximizedPlan = resolveStartupBounds(
          args: const FwArgs.defaults(),
          persisted: persisted,
          monitors: const [MonitorRect(x: 0, y: 0, width: 1920, height: 1080)],
        );
        expect(maximizedPlan.maximize, isTrue);
      },
    );

    test(
      'clamps oversized left-overhanging window and supports negative secondary monitor',
      () {
        const persisted = PersistedWindowBounds(
          x: -1600,
          y: 40,
          width: 2200,
          height: 800,
          maximized: false,
        );
        final plan = resolveStartupBounds(
          args: const FwArgs.defaults(),
          persisted: persisted,
          monitors: const [MonitorRect(x: 0, y: 0, width: 1280, height: 720)],
        );
        final bounds = plan.completeBounds!;
        expect(bounds.width, 1280);
        expect(bounds.height, 720);
        expect(
          bounds.x + bounds.width,
          greaterThanOrEqualTo(kMinVisibleOverlapWidth),
        );
        expect(bounds.y, greaterThanOrEqualTo(0));

        // Negative-coordinate left monitor preserves window cleanly
        const leftMonPersisted = PersistedWindowBounds(
          x: -1500,
          y: 100,
          width: 1000,
          height: 700,
          maximized: false,
        );
        final leftPlan = resolveStartupBounds(
          args: const FwArgs.defaults(),
          persisted: leftMonPersisted,
          monitors: const [
            MonitorRect(x: 0, y: 0, width: 1920, height: 1080),
            MonitorRect(x: -1920, y: 0, width: 1920, height: 1080),
          ],
        );
        expect(
          leftPlan.completeBounds,
          const WindowBounds(x: -1500, y: 100, width: 1000, height: 700),
        );
      },
    );

    test(
      're-centers on primary monitor when previous secondary monitor disappeared and handles empty monitors',
      () {
        const persisted = PersistedWindowBounds(
          x: 2400,
          y: 100,
          width: 1000,
          height: 700,
          maximized: false,
        );
        final plan = resolveStartupBounds(
          args: const FwArgs.defaults(),
          persisted: persisted,
          monitors: const [MonitorRect(x: 0, y: 0, width: 1920, height: 1080)],
        );
        expect(
          plan.completeBounds,
          const WindowBounds(x: 460, y: 190, width: 1000, height: 700),
        );

        final emptyMonPlan = resolveStartupBounds(
          args: const FwArgs.defaults(),
          persisted: persisted,
          monitors: const [],
        );
        expect(
          emptyMonPlan.completeBounds,
          const WindowBounds(x: 2400, y: 100, width: 1000, height: 700),
        );
      },
    );

    test(
      'persists, reloads, and ignores corrupted or invalid bounds files',
      () {
        final tempDir = Directory.systemTemp.createTempSync('fw_bounds_test_');
        addTearDown(() => tempDir.deleteSync(recursive: true));

        final filePath = joinPath(tempDir.path, 'window-bounds.json');
        expect(loadPersistedBoundsSync(filePath), isNull);

        const snapshot = PersistedWindowBounds(
          x: 120,
          y: 80,
          width: 1120,
          height: 740,
          maximized: false,
        );
        savePersistedBoundsSync(filePath, snapshot);
        expect(loadPersistedBoundsSync(filePath), snapshot);

        File(filePath).writeAsStringSync('{broken');
        expect(loadPersistedBoundsSync(filePath), isNull);

        expect(
          PersistedWindowBounds.tryFromJson({
            'x': 10,
            'y': 20,
            'width': 800,
            'height': 600,
          })?.maximized,
          isFalse,
        );
      },
    );
  });
}
