// Frame-time logger for measuring jank on a device. Off unless the app is
// built with --dart-define=SA3AR_PERF=true, so normal builds carry no cost.
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

const perfProbeOn = bool.fromEnvironment('SA3AR_PERF');

/// Every two seconds: how many frames were drawn, how many took longer than one 60 Hz
/// or one 120 Hz slot on either thread, and the middle and slow end of both, in ms.
void startPerfProbe() {
  if (!perfProbeOn) return;
  final build = <int>[], raster = <int>[];
  var over60 = 0, over120 = 0;
  var since = DateTime.now();
  String at(List<int> v, double q) =>
      (v[((v.length - 1) * q).round()] / 1000).toStringAsFixed(1);
  SchedulerBinding.instance.addTimingsCallback((timings) {
    for (final t in timings) {
      final b = t.buildDuration.inMicroseconds,
          r = t.rasterDuration.inMicroseconds;
      build.add(b);
      raster.add(r);
      if (b > 16667 || r > 16667) over60++;
      if (b > 8333 || r > 8333) over120++;
    }
    if (DateTime.now().difference(since).inMilliseconds >= 2000) {
      build.sort();
      raster.sort();
      debugPrint(
        'PERF frames=${build.length} over60=$over60 over120=$over120 '
        'build=${at(build, .5)}/${at(build, .9)}/${at(build, 1)} '
        'raster=${at(raster, .5)}/${at(raster, .9)}/${at(raster, 1)}',
      );
      build.clear();
      raster.clear();
      over60 = over120 = 0;
      since = DateTime.now();
    }
  });
}
