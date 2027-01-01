import 'dart:io';

/// This Mac's memory in bytes; null when it can't be asked.
Future<int?> macMemoryBytes() async {
  try {
    final r = await Process.run('/usr/sbin/sysctl', ['-n', 'hw.memsize']);
    return int.tryParse('${r.stdout}'.trim());
  } catch (_) {
    return null;
  }
}

/// How much of it decoded pages may take while a comic is open (the cache is
/// emptied on closing): a tenth, and always room for the ten or so pages of a
/// big scan that the reader has around the open one. A 3200 by 4920 page takes
/// 60 MB.
int macPageCacheBytes(int? memory) {
  const mb = 1024 * 1024;
  return ((memory ?? 0) ~/ 10).clamp(640 * mb, 1536 * mb);
}
