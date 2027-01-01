import 'dart:io';

int _atomicTempSeq = 0;

/// 规范化目录路径（裁掉多余尾部分隔符，同时保留盘符根 `C:\` 与 POSIX 根 `/`）。
String normalizeDirPath(String raw) {
  var out = raw.trim();
  while (out.length > 1 && (out.endsWith(r'\') || out.endsWith('/'))) {
    // 保留 Windows 盘符根（如 `C:\` 或 `C:/`）。
    if (out.length == 3 && out[1] == ':') {
      break;
    }
    out = out.substring(0, out.length - 1);
  }
  return out;
}

/// 拼接子路径段，避免在盘符根或尾部已带分隔符时产生双分隔符。
String joinPath(String parent, String child) {
  final cleanParent = normalizeDirPath(parent);
  if (cleanParent.isEmpty) return child;
  if (cleanParent.endsWith(r'\') || cleanParent.endsWith('/')) {
    return '$cleanParent$child';
  }
  return '$cleanParent${Platform.pathSeparator}$child';
}

/// 同步原子落盘：写入唯一临时文件并 flush，成功后原子重命名覆盖目标文件，失败自动清理临时文件。
void writeFileAtomicSync(File target, String content) {
  target.parent.createSync(recursive: true);
  final seq = ++_atomicTempSeq;
  final stamp = DateTime.now().microsecondsSinceEpoch;
  final tmp = File('${target.path}.$pid.$stamp.$seq.tmp');
  var renamed = false;
  try {
    tmp.writeAsStringSync(content, flush: true);
    tmp.renameSync(target.path);
    renamed = true;
  } finally {
    if (!renamed && tmp.existsSync()) {
      try {
        tmp.deleteSync();
      } on FileSystemException {
        // Best-effort cleanup of abandoned temp file after write failure.
      }
    }
  }
}
