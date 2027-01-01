import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'fs_atomic.dart';
import 'fw_args.dart';

const int kHiddenPositionThreshold = -9000;
const int kMinWindowWidth = 320;
const int kMinWindowHeight = 220;
const int kMinVisibleOverlapWidth = 80;
const int kMinVisibleOverlapHeight = 48;

class WindowBounds {
  const WindowBounds({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final int x;
  final int y;
  final int width;
  final int height;

  bool get isValid {
    if (x <= kHiddenPositionThreshold || y <= kHiddenPositionThreshold) {
      return false;
    }
    return width >= kMinWindowWidth && height >= kMinWindowHeight;
  }

  Map<String, dynamic> toJson() => {
    'x': x,
    'y': y,
    'width': width,
    'height': height,
  };

  @override
  bool operator ==(Object other) =>
      other is WindowBounds &&
      x == other.x &&
      y == other.y &&
      width == other.width &&
      height == other.height;

  @override
  int get hashCode => Object.hash(x, y, width, height);
}

class PersistedWindowBounds {
  const PersistedWindowBounds({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.maximized,
  });

  final int x;
  final int y;
  final int width;
  final int height;
  final bool maximized;

  WindowBounds get windowBounds =>
      WindowBounds(x: x, y: y, width: width, height: height);

  Map<String, dynamic> toJson() => {
    'x': x,
    'y': y,
    'width': width,
    'height': height,
    'maximized': maximized,
  };

  static PersistedWindowBounds? tryFromJson(Object? decoded) {
    if (decoded is! Map<String, dynamic>) return null;
    final x = decoded['x'];
    final y = decoded['y'];
    final width = decoded['width'];
    final height = decoded['height'];
    final maximized = decoded['maximized'];
    if (x is! int || y is! int || width is! int || height is! int) return null;
    final parsed = PersistedWindowBounds(
      x: x,
      y: y,
      width: width,
      height: height,
      maximized: maximized is bool ? maximized : false,
    );
    return parsed.windowBounds.isValid ? parsed : null;
  }

  @override
  bool operator ==(Object other) =>
      other is PersistedWindowBounds &&
      x == other.x &&
      y == other.y &&
      width == other.width &&
      height == other.height &&
      maximized == other.maximized;

  @override
  int get hashCode => Object.hash(x, y, width, height, maximized);
}

class MonitorRect {
  const MonitorRect({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final int x;
  final int y;
  final int width;
  final int height;
}

class StartupBoundsPlan {
  const StartupBoundsPlan({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.maximize,
  });

  final int? x;
  final int? y;
  final int? width;
  final int? height;
  final bool maximize;

  WindowBounds? get completeBounds {
    if (x != null && y != null && width != null && height != null) {
      return WindowBounds(x: x!, y: y!, width: width!, height: height!);
    }
    return null;
  }

  bool get hasPartialBounds =>
      (x != null && y != null) || (width != null && height != null);
}

StartupBoundsPlan resolveStartupBounds({
  required FwArgs args,
  required PersistedWindowBounds? persisted,
  required List<MonitorRect> monitors,
}) {
  final hasExtPos = args.x != null && args.y != null;
  final hasExtSize = args.width != null && args.height != null;
  if (hasExtPos && hasExtSize) {
    return StartupBoundsPlan(
      x: args.x,
      y: args.y,
      width: args.width,
      height: args.height,
      maximize: false,
    );
  }

  final sanitized = persisted == null
      ? null
      : _sanitizeForMonitors(persisted, monitors);
  return StartupBoundsPlan(
    x: hasExtPos ? args.x : sanitized?.x,
    y: hasExtPos ? args.y : sanitized?.y,
    width: hasExtSize ? args.width : sanitized?.width,
    height: hasExtSize ? args.height : sanitized?.height,
    maximize: !hasExtPos && !hasExtSize && (sanitized?.maximized ?? false),
  );
}

PersistedWindowBounds _sanitizeForMonitors(
  PersistedWindowBounds bounds,
  List<MonitorRect> monitors,
) {
  var width = math.max(bounds.width, kMinWindowWidth);
  var height = math.max(bounds.height, kMinWindowHeight);
  if (monitors.isEmpty) {
    return PersistedWindowBounds(
      x: bounds.x,
      y: bounds.y,
      width: width,
      height: height,
      maximized: bounds.maximized,
    );
  }

  final target = _bestOverlappingMonitor(
    bounds.x,
    bounds.y,
    width,
    height,
    monitors,
  );
  if (target != null) {
    width = math.min(width, math.max(target.width, kMinWindowWidth));
    height = math.min(height, math.max(target.height, kMinWindowHeight));
    final minX = target.x + kMinVisibleOverlapWidth - width;
    final maxX = target.x + target.width - kMinVisibleOverlapWidth;
    final x = minX <= maxX ? bounds.x.clamp(minX, maxX) : target.x;
    final maxY = math.max(
      target.y,
      target.y + target.height - kMinVisibleOverlapHeight,
    );
    final y = bounds.y.clamp(target.y, maxY);
    return PersistedWindowBounds(
      x: x,
      y: y,
      width: width,
      height: height,
      maximized: bounds.maximized,
    );
  }

  final primary = monitors.first;
  width = math.min(width, math.max(primary.width, kMinWindowWidth));
  height = math.min(height, math.max(primary.height, kMinWindowHeight));
  final offsetX = math.max(0, (primary.width - width) ~/ 2);
  final offsetY = math.max(0, (primary.height - height) ~/ 2);
  return PersistedWindowBounds(
    x: primary.x + offsetX,
    y: primary.y + offsetY,
    width: width,
    height: height,
    maximized: bounds.maximized,
  );
}

MonitorRect? _bestOverlappingMonitor(
  int x,
  int y,
  int width,
  int height,
  List<MonitorRect> monitors,
) {
  final winRight = x + width;
  final winBottom = y + height;
  MonitorRect? best;
  var bestArea = -1;

  for (final monitor in monitors) {
    final monRight = monitor.x + monitor.width;
    final monBottom = monitor.y + monitor.height;
    final int overlapW =
        math.min<int>(winRight, monRight) - math.max<int>(x, monitor.x);
    final int overlapH =
        math.min<int>(winBottom, monBottom) - math.max<int>(y, monitor.y);
    if (overlapW >= kMinVisibleOverlapWidth &&
        overlapH >= kMinVisibleOverlapHeight) {
      final int area = overlapW * overlapH;
      if (area > bestArea) {
        bestArea = area;
        best = monitor;
      }
    }
  }
  return best;
}

PersistedWindowBounds? loadPersistedBoundsSync(String filePath) {
  final file = File(filePath);
  if (!file.existsSync()) return null;
  try {
    return PersistedWindowBounds.tryFromJson(
      jsonDecode(file.readAsStringSync()),
    );
  } on FormatException {
    return null;
  } on FileSystemException {
    return null;
  }
}

void savePersistedBoundsSync(String filePath, PersistedWindowBounds bounds) {
  final payload =
      '${const JsonEncoder.withIndent('  ').convert(bounds.toJson())}\n';
  writeFileAtomicSync(File(filePath), payload);
}
