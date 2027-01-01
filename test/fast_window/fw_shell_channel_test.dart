import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:v5_reference_app_flutter/fast_window/fw_shell_channel.dart';
import 'package:v5_reference_app_flutter/fast_window/window_bounds.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WindowsFwWindowDriver method channel codec', () {
    test(
      'marshals all 14 outbound calls, filters invalid monitor rects, handles tray callbacks, and cleans up on dispose',
      () async {
        const channel = MethodChannel('com.fastwindow.test/shell');
        final log = <MethodCall>[];
        var trayShowCount = 0;
        var trayQuitCount = 0;

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              log.add(call);
              return switch (call.method) {
                'getPhysicalBounds' => {
                  'x': 10,
                  'y': 20,
                  'width': 800,
                  'height': 600,
                },
                'getMonitorRects' => [
                  {'x': 0, 'y': 0, 'width': 1920, 'height': 1080},
                  {'x': 0, 'y': 0, 'width': 0, 'height': 1080},
                  'invalid-entry',
                ],
                'isVisible' => true,
                'isFocused' => null,
                'isMinimized' => false,
                'isMaximized' => true,
                _ => null,
              };
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final driver = WindowsFwWindowDriver(
          channel: channel,
          onTrayShow: () async => trayShowCount++,
          onTrayQuit: () async => trayQuitCount++,
        );

        expect(
          await driver.getPhysicalBounds(),
          const WindowBounds(x: 10, y: 20, width: 800, height: 600),
        );
        await driver.setPhysicalBounds(
          const WindowBounds(x: 5, y: 6, width: 700, height: 500),
        );
        final monitors = await driver.getMonitorRects();
        expect(monitors, hasLength(1));
        expect(monitors.first.width, 1920);
        await driver.hideOffscreenNoAnim();
        await driver.showAndFocus(maximize: true);
        expect(await driver.isVisible(), isTrue);
        expect(await driver.isFocused(), isFalse);
        expect(await driver.isMinimized(), isFalse);
        expect(await driver.isMaximized(), isTrue);
        await driver.setAlwaysOnTop(true);
        await driver.setSkipTaskbar(true);
        await driver.installTray(
          tooltip: 'tip',
          showLabel: 'show',
          quitLabel: 'quit',
        );
        await driver.removeTray();
        await driver.writeStdoutLine('{"type":"ping"}');
        await driver.destroyWindow();

        expect(
          log.map((c) => c.method),
          containsAll([
            'getPhysicalBounds',
            'setPhysicalBounds',
            'getMonitorRects',
            'hideOffscreenNoAnim',
            'showAndFocus',
            'isVisible',
            'isFocused',
            'isMinimized',
            'isMaximized',
            'setAlwaysOnTop',
            'setSkipTaskbar',
            'installTray',
            'removeTray',
            'writeStdoutLine',
            'destroyWindow',
          ]),
        );

        // Inbound native tray callbacks
        const codec = StandardMethodCodec();
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              channel.name,
              codec.encodeMethodCall(const MethodCall('onTrayShow')),
              (_) {},
            );
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              channel.name,
              codec.encodeMethodCall(const MethodCall('onTrayQuit')),
              (_) {},
            );
        expect(trayShowCount, 1);
        expect(trayQuitCount, 1);

        await driver.dispose();
      },
    );
  });
}
