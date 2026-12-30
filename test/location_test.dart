// Part: #jo-only
// GPS -> delivery region mapping (pure functions, no device needed).
import 'package:flutter_application_1/core/location.dart';
import 'package:flutter_application_1/engine/builder.dart' show Governorate;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('geocoder names map to delivery regions (English and Arabic)', () {
    expect(governorateFor('Cairo Governorate'), Governorate.cairoGiza);
    expect(governorateFor('الجيزة'), Governorate.cairoGiza);
    expect(governorateFor('Alexandria Governorate'), Governorate.alexandria);
    expect(governorateFor('Dakahlia Governorate'), Governorate.delta);
    expect(governorateFor('الشرقية'), Governorate.delta);
    expect(governorateFor('Aswan Governorate'), Governorate.upperEgypt);
    expect(governorateFor(null), isNull);
  });

  test('coordinates fall back to a sensible region', () {
    expect(governorateAt(30.05, 31.24), Governorate.cairoGiza); // Tahrir
    expect(governorateAt(31.2, 29.92), Governorate.alexandria);
    expect(governorateAt(31.04, 31.38), Governorate.delta); // Mansoura
    expect(governorateAt(24.09, 32.9), Governorate.upperEgypt); // Aswan
  });
}
