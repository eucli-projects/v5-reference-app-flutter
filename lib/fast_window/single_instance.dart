import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'control_server.dart';
import 'fs_atomic.dart';
import 'fw_args.dart';

typedef _AllowSetForegroundWindowNative =
    ffi.Int32 Function(ffi.Uint32 dwProcessId);
typedef _AllowSetForegroundWindowDart = int Function(int dwProcessId);

void _allowWindowsForegroundActivation(int targetPid) {
  if (!Platform.isWindows || targetPid <= 0) return;
  try {
    final user32 = ffi.DynamicLibrary.open('user32.dll');
    final allowFn = user32
        .lookupFunction<
          _AllowSetForegroundWindowNative,
          _AllowSetForegroundWindowDart
        >('AllowSetForegroundWindow');
    allowFn(targetPid);
  } on ArgumentError {
    // Best-effort Windows foreground grant; forwarding continues regardless.
  }
}

const String kSingleInstanceServerId = 'single-instance';

class _InstanceState {
  const _InstanceState({
    required this.appId,
    required this.desktopIdentifier,
    required this.serverId,
    required this.addr,
    required this.token,
    required this.pidValue,
    required this.updatedAt,
  });

  final String appId;
  final String desktopIdentifier;
  final String serverId;
  final String addr;
  final String token;
  final int pidValue;
  final int updatedAt;

  Map<String, dynamic> toJson() => {
    'appId': appId,
    'desktopIdentifier': desktopIdentifier,
    'serverId': serverId,
    'addr': addr,
    'token': token,
    'pid': pidValue,
    'updatedAt': updatedAt,
  };

  static _InstanceState? tryParse(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final appId = decoded['appId'];
      final desktopIdentifier = decoded['desktopIdentifier'];
      final serverId = decoded['serverId'];
      final addr = decoded['addr'];
      final token = decoded['token'];
      final pidValue = decoded['pid'];
      final updatedAt = decoded['updatedAt'];
      if (appId is! String ||
          desktopIdentifier is! String ||
          serverId is! String ||
          addr is! String ||
          token is! String ||
          pidValue is! int ||
          updatedAt is! int) {
        return null;
      }
      return _InstanceState(
        appId: appId,
        desktopIdentifier: desktopIdentifier,
        serverId: serverId,
        addr: addr,
        token: token,
        pidValue: pidValue,
        updatedAt: updatedAt,
      );
    } on FormatException {
      return null;
    }
  }
}

/// 按 `desktopIdentifier` 隔离的单实例保护与二次启动转发器。
///
/// 通过回环 TCP 实时探活与令牌鉴权判定主实例存活（不设短周期盲目过期阈值，避免托盘长驻误判），
/// 并在清理状态文件前校验 `pid + token` 归属，防止并发或异常退出误删新主实例状态。
class SingleInstanceManager {
  SingleInstanceManager({
    required this.appId,
    required this.desktopIdentifier,
    required this.stateFilePath,
  });

  final String appId;
  final String desktopIdentifier;
  final String stateFilePath;
  FwControlServer? _server;
  String? _ownedToken;

  Future<bool> forwardToExisting(FwArgs args) async {
    final file = File(stateFilePath);
    if (!file.existsSync()) return false;
    final String raw;
    try {
      raw = file.readAsStringSync();
    } on FileSystemException {
      return false;
    }
    final state = _InstanceState.tryParse(raw);
    if (state == null || !_isValidState(state)) {
      _removeStateFileIfMatches(expectedToken: null);
      return false;
    }
    final action = _forwardedAction(args);
    if (action == 'show') {
      _allowWindowsForegroundActivation(state.pidValue);
    }
    final outcome = await postControlRequestDetailed(
      addr: state.addr,
      token: state.token,
      action: action,
      command: args.command,
      expectedAppId: appId,
      expectedServerId: kSingleInstanceServerId,
    );
    switch (outcome) {
      case ControlPostOutcome.ok:
        return true;
      case ControlPostOutcome.rejectedByPrimary:
        // 主实例存活且已通过令牌鉴权，仅参数/命令被拒绝：严禁删除活体状态或拉起重复实例。
        return true;
      case ControlPostOutcome.unreachable:
        _removeStateFileIfMatches(expectedToken: state.token);
        return false;
    }
  }

  Future<void> startPrimary({required FwControlActionHandler onAction}) async {
    final server = await FwControlServer.start(
      appId: appId,
      serverId: kSingleInstanceServerId,
      tokenPrefix: '$appId-single',
      announceToStdout: false,
      stdoutWriter: (_) {},
      onAction: onAction,
    );
    try {
      _writeStateFile(server.endpoint);
    } catch (_) {
      await server.close();
      rethrow;
    }
    _server = server;
    _ownedToken = server.endpoint.token;
  }

  Future<void> dispose() async {
    final token = _ownedToken;
    _ownedToken = null;
    if (token != null) {
      _removeStateFileIfMatches(expectedToken: token, requireCurrentPid: true);
    }
    final server = _server;
    _server = null;
    if (server != null) {
      await server.close();
    }
  }

  String _forwardedAction(FwArgs args) {
    return switch (args.action) {
      'hide' => 'hide',
      'close' when args.launched => 'close',
      _ => 'show',
    };
  }

  bool _isValidState(_InstanceState state) {
    if (state.appId != appId ||
        state.desktopIdentifier != desktopIdentifier ||
        state.serverId != kSingleInstanceServerId ||
        state.token.trim().isEmpty ||
        state.pidValue <= 0 ||
        state.updatedAt <= 0) {
      return false;
    }
    return _isLoopbackAddr(state.addr);
  }

  bool _isLoopbackAddr(String addr) {
    final parts = addr.split(':');
    if (parts.length != 2) return false;
    final host = InternetAddress.tryParse(parts[0]);
    final port = int.tryParse(parts[1]);
    return host != null &&
        host.isLoopback &&
        port != null &&
        port > 0 &&
        port <= 65535;
  }

  void _writeStateFile(ControlEndpoint endpoint) {
    final state = _InstanceState(
      appId: appId,
      desktopIdentifier: desktopIdentifier,
      serverId: kSingleInstanceServerId,
      addr: endpoint.addr,
      token: endpoint.token,
      pidValue: pid,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    final payload =
        '${const JsonEncoder.withIndent('  ').convert(state.toJson())}\n';
    writeFileAtomicSync(File(stateFilePath), payload);
  }

  void _removeStateFileIfMatches({
    required String? expectedToken,
    bool requireCurrentPid = false,
  }) {
    final file = File(stateFilePath);
    if (!file.existsSync()) return;
    if (expectedToken != null || requireCurrentPid) {
      try {
        final existing = _InstanceState.tryParse(file.readAsStringSync());
        if (existing != null) {
          if (expectedToken != null && existing.token != expectedToken) return;
          if (requireCurrentPid && existing.pidValue != pid) return;
        }
      } on FileSystemException {
        return;
      }
    }
    try {
      file.deleteSync();
    } on FileSystemException {
      // Ignore cleanup races during teardown.
    }
  }
}
