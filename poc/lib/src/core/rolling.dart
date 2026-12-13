import 'dart:collection';
import 'dart:math' as math;

/// Fixed-capacity rolling window. Oldest entries fall off the front.
class RollingWindow<T> {
  RollingWindow(this.capacity) : assert(capacity > 0);

  final int capacity;
  final Queue<T> _items = Queue<T>();

  void add(T value) {
    _items.addLast(value);
    while (_items.length > capacity) {
      _items.removeFirst();
    }
  }

  void clear() => _items.clear();

  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;
  bool get isNotEmpty => _items.isNotEmpty;
  List<T> get values => _items.toList(growable: false);
  T? get last => _items.isEmpty ? null : _items.last;
}

extension NumericWindow on RollingWindow<double> {
  double get mean {
    if (isEmpty) return 0;
    var sum = 0.0;
    for (final v in values) {
      sum += v;
    }
    return sum / length;
  }

  double get rms {
    if (isEmpty) return 0;
    var sum = 0.0;
    for (final v in values) {
      sum += v * v;
    }
    return math.sqrt(sum / length);
  }

  double percentile(double p) {
    if (isEmpty) return 0;
    final sorted = values..sort();
    final idx = ((sorted.length - 1) * p).round().clamp(0, sorted.length - 1);
    return sorted[idx];
  }
}

/// Counters and latency distribution for the debug HUD. This is the PoC's
/// actual deliverable for Q2, so it is kept deliberately cheap to update.
class PipelineMetrics {
  final RollingWindow<double> _latenciesMs = RollingWindow<double>(120);
  final RollingWindow<double> _analysisIntervalsMs = RollingWindow<double>(60);

  int framesReceived = 0;
  int framesDropped = 0;
  int framesAnalyzed = 0;
  int maxQueueDepth = 0;

  Duration? _lastAnalysisStart;

  void recordReceived() => framesReceived++;

  void recordDropped() => framesDropped++;

  void recordAnalysisStart(Duration now) {
    final prev = _lastAnalysisStart;
    if (prev != null) {
      _analysisIntervalsMs.add((now - prev).inMicroseconds / 1000.0);
    }
    _lastAnalysisStart = now;
  }

  void recordAnalysisEnd(double millis) {
    framesAnalyzed++;
    _latenciesMs.add(millis);
  }

  void observeQueueDepth(int depth) {
    if (depth > maxQueueDepth) maxQueueDepth = depth;
  }

  double get p50 => _latenciesMs.percentile(0.50);
  double get p95 => _latenciesMs.percentile(0.95);
  double get meanLatency => _latenciesMs.mean;

  double get analysisFps {
    final interval = _analysisIntervalsMs.mean;
    return interval <= 0 ? 0 : 1000.0 / interval;
  }

  void reset() {
    _latenciesMs.clear();
    _analysisIntervalsMs.clear();
    framesReceived = 0;
    framesDropped = 0;
    framesAnalyzed = 0;
    maxQueueDepth = 0;
    _lastAnalysisStart = null;
  }
}
