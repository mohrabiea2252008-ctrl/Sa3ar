// Part: #jo-only
import 'package:flutter_application_1/widgets/near_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('distance matches a known pair (Tahrir to Raml Station ~180 km)', () {
    expect(distanceKm(30.0444, 31.2357, 31.2001, 29.9187), closeTo(179, 4));
    expect(distanceKm(30, 31, 30, 31), 0);
  });

  test('nearest area: Alexandria picks Smouha, Tahrir picks Bostan Mall', () {
    expect(nearestAreas(31.2001, 29.9187).first.$1.name, 'Smouha');
    expect(
      nearestAreas(30.0444, 31.2357).first.$1.name,
      'Bostan Mall, Downtown',
    );
    expect(nearestAreas(29.96, 31.25).first.$1.name, 'Maadi');
  });

  test('drive time grows with distance and is never zero', () {
    expect(driveMinutes(0), 1);
    expect(driveMinutes(10), greaterThan(driveMinutes(5)));
  });
}
