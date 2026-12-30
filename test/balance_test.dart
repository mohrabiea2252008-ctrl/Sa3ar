// Part: #jo-only
import 'package:flutter_application_1/core/build_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('gpuBalance flags lopsided CPU/GPU spend', () {
    expect(gpuBalance(10000, 20000).key, 'balance_ok'); // GPU 2x CPU
    expect(gpuBalance(20000, 10000).key, 'balance_gpu_low'); // CPU-heavy
    expect(gpuBalance(5000, 40000).key, 'balance_cpu_low'); // GPU 8x CPU
    expect(gpuBalance(0, 0).share, 0); // empty slots never divide by zero
  });
}
