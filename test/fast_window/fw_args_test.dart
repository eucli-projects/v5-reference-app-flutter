import 'package:flutter_test/flutter_test.dart';
import 'package:v5_reference_app_flutter/fast_window/fw_args.dart';

void main() {
  group('FwArgs.parse', () {
    test('returns standalone defaults when no flags provided', () {
      final parsed = FwArgs.parse(const []);
      expect(parsed.launched, isFalse);
      expect(parsed.isStandalone, isTrue);
      expect(parsed.action, 'toggle');
      expect(parsed.mode, 'default');
      expect(parsed.command, isNull);
      expect(parsed.x, isNull);
      expect(parsed.y, isNull);
      expect(parsed.width, isNull);
      expect(parsed.height, isNull);
    });

    test(
      'parses full host launch flags including negative coordinates and trimmed command',
      () {
        final parsed = FwArgs.parse(const [
          '--fw-launched',
          '--fw-action',
          'show',
          '--fw-mode',
          'top',
          '--fw-command',
          '  open-settings  ',
          '--fw-x',
          '-1200',
          '--fw-y',
          '80',
          '--fw-width',
          '1080',
          '--fw-height',
          '720',
        ]);
        expect(parsed.launched, isTrue);
        expect(parsed.isStandalone, isFalse);
        expect(parsed.action, 'show');
        expect(parsed.mode, 'top');
        expect(parsed.command, 'open-settings');
        expect(parsed.x, -1200);
        expect(parsed.y, 80);
        expect(parsed.width, 1080);
        expect(parsed.height, 720);
      },
    );

    test('parses hide, close, and window mode accurately', () {
      final hidden = FwArgs.parse(const [
        '--fw-action',
        'hide',
        '--fw-mode',
        'window',
      ]);
      expect(hidden.action, 'hide');
      expect(hidden.mode, 'window');

      final closed = FwArgs.parse(const [
        '--fw-launched',
        '--fw-action',
        'close',
      ]);
      expect(closed.launched, isTrue);
      expect(closed.action, 'close');
    });

    test(
      'ignores invalid action, mode, non-positive size, non-int coords, and trailing valueless flags',
      () {
        final parsed = FwArgs.parse(const [
          '--fw-action',
          'bogus',
          '--fw-mode',
          'floating',
          '--fw-command',
          '--fw-launched',
          '--fw-x',
          'not-an-int',
          '--fw-y',
          'nan',
          '--fw-width',
          '0',
          '--fw-height',
          '-20',
        ]);
        expect(parsed.launched, isTrue);
        expect(parsed.action, 'toggle');
        expect(parsed.mode, 'default');
        expect(parsed.command, isNull);
        expect(parsed.x, isNull);
        expect(parsed.y, isNull);
        expect(parsed.width, isNull);
        expect(parsed.height, isNull);

        final trailing = FwArgs.parse(const ['--fw-action', '--fw-x']);
        expect(trailing.action, 'toggle');
        expect(trailing.x, isNull);
      },
    );
  });
}
