import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Timestamped log file, written off the analysis path.
///
/// Lines are buffered and flushed on a timer rather than written inline: the
/// log exists to measure a loop whose latency is the thing under test, so it
/// must not become part of what it measures.
class DiagnosticLog {
  DiagnosticLog();

  static const int _flushThresholdLines = 60;
  static const Duration _flushInterval = Duration(seconds: 2);

  final List<String> _pending = [];

  File? _file;
  IOSink? _sink;
  Timer? _flushTimer;
  bool _enabled = false;
  int _lineCount = 0;
  String? _lastError;

  bool get isEnabled => _enabled;
  String? get path => _file?.path;
  int get lineCount => _lineCount;
  String? get lastError => _lastError;

  Future<bool> enable(List<String> header) async {
    if (_enabled) return true;
    try {
      final dir =
          await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
      final logDir = Directory('${dir.path}/logs');
      if (!await logDir.exists()) await logDir.create(recursive: true);

      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '')
          .replaceAll('-', '')
          .split('.')
          .first;
      _file = File('${logDir.path}/perfectframe-$stamp.log');
      _sink = _file!.openWrite(mode: FileMode.writeOnly);
      _enabled = true;
      _lineCount = 0;
      _lastError = null;

      for (final line in header) {
        _write(line);
      }
      _write('');
      _flushTimer = Timer.periodic(_flushInterval, (_) => unawaited(flush()));
      await flush();
      return true;
    } catch (e) {
      _lastError = '$e';
      _enabled = false;
      return false;
    }
  }

  Future<void> disable() async {
    if (!_enabled) return;
    _enabled = false;
    _flushTimer?.cancel();
    _flushTimer = null;
    event('LOG', 'stopped');
    await flush();
    try {
      await _sink?.flush();
      await _sink?.close();
    } catch (_) {
      // Closing a sink that already failed is not worth reporting.
    }
    _sink = null;
  }

  void event(String tag, String message) {
    if (!_enabled) return;
    _write('${_stamp()} $tag $message');
  }

  void error(String tag, Object error, [StackTrace? stack]) {
    if (!_enabled) return;
    _write('${_stamp()} ERROR $tag $error');
    if (stack != null) {
      for (final line in stack.toString().split('\n').take(8)) {
        if (line.trim().isEmpty) continue;
        _write('    $line');
      }
    }
  }

  void frame(String line) {
    if (!_enabled) return;
    _write('${_stamp()} FRAME $line');
  }

  void _write(String line) {
    _pending.add(line);
    _lineCount++;
    if (_pending.length >= _flushThresholdLines) {
      unawaited(flush());
    }
  }

  Future<void> flush() async {
    final sink = _sink;
    if (sink == null || _pending.isEmpty) return;
    final batch = List<String>.from(_pending);
    _pending.clear();
    try {
      sink.writeln(batch.join('\n'));
      await sink.flush();
    } catch (e) {
      _lastError = '$e';
    }
  }

  String _stamp() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    String three(int v) => v.toString().padLeft(3, '0');
    return '${two(now.hour)}:${two(now.minute)}:${two(now.second)}.'
        '${three(now.millisecond)}';
  }

  /// Every log this session has produced, newest first.
  Future<List<File>> listLogs() async {
    try {
      final dir =
          await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
      final logDir = Directory('${dir.path}/logs');
      if (!await logDir.exists()) return const [];
      final files =
          logDir
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.log'))
              .toList()
            ..sort((a, b) => b.path.compareTo(a.path));
      return files;
    } catch (e) {
      debugPrint('listLogs failed: $e');
      return const [];
    }
  }
}
