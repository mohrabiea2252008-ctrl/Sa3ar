// GPS -> governorate, so delivery costs are priced for where the user is.
// Uses the platform location service (Google Play services' fused provider on
// Android) and its reverse geocoder.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

import '../engine/builder.dart' show Governorate;
import 'app_state.dart';

enum LocateStep { idle, permission, gps, address, done, failed }

class LocationState extends ChangeNotifier {
  LocateStep step = LocateStep.idle;
  String? place; // "Nasr City, Cairo"
  String? error;
  double? lat, lng;
  bool outsideEgypt = false;

  bool get busy =>
      step == LocateStep.permission ||
      step == LocateStep.gps ||
      step == LocateStep.address;

  void _set(LocateStep s) {
    step = s;
    notifyListeners();
  }

  Future<void> locate() async {
    if (busy) return;
    error = null;
    try {
      _set(LocateStep.permission);
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw 'Location is turned off. Turn it on in settings.';
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        throw 'Location permission denied. Pick your region manually.';
      }
      _set(LocateStep.gps);
      Position pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 15),
          ),
        );
      } on TimeoutException {
        // Indoors / no fix yet: the last known position is good enough for a region.
        pos =
            await Geolocator.getLastKnownPosition() ??
            (throw 'No GPS signal yet. Try again near a window, or pick your region.');
      }
      lat = pos.latitude;
      lng = pos.longitude;
      _set(LocateStep.address);
      String? area, city, country;
      try {
        final marks = await Geocoding().placemarkFromCoordinates(
          pos.latitude,
          pos.longitude,
        );
        if (marks.isNotEmpty) {
          final m = marks.first;
          area = m.administrativeArea;
          city = (m.subAdministrativeArea?.isNotEmpty ?? false)
              ? m.subAdministrativeArea
              : m.locality;
          country = m.isoCountryCode;
        }
      } catch (_) {} // no geocoder: fall back to coordinates below
      outsideEgypt = country != null
          ? country != 'EG'
          : !_inEgypt(pos.latitude, pos.longitude);
      final gov = outsideEgypt
          ? Governorate.cairoGiza
          : governorateFor(area) ?? governorateAt(pos.latitude, pos.longitude);
      place = [
        city,
        area,
      ].whereType<String>().where((s) => s.isNotEmpty).toSet().join(', ');
      if (place!.isEmpty) {
        place =
            '${pos.latitude.toStringAsFixed(3)}, ${pos.longitude.toStringAsFixed(3)}';
      }
      appState.setGovernorate(gov);
      _set(LocateStep.done);
    } catch (e) {
      error = e is String ? e : 'Could not get your location.';
      _set(LocateStep.failed);
    }
  }
}

final locationState = LocationState();

bool _inEgypt(double lat, double lng) =>
    lat > 21.7 && lat < 31.8 && lng > 24.7 && lng < 36.9;

/// Governorate name (English or Arabic, as the geocoder returns it) -> delivery region.
@visibleForTesting
Governorate? governorateFor(String? area) {
  if (area == null || area.isEmpty) return null;
  final a = area.toLowerCase();
  bool any(List<String> keys) => keys.any(a.contains);
  if (any(['cairo', 'giza', 'qalyubia', 'القاهرة', 'الجيزة', 'القليوبية'])) {
    return Governorate.cairoGiza;
  }
  if (any(['alexandria', 'الإسكندرية', 'الاسكندرية'])) {
    return Governorate.alexandria;
  }
  if (any([
    'dakahlia',
    'gharbia',
    'monufia',
    'menofia',
    'sharqia',
    'sharkia',
    'kafr',
    'damietta',
    'beheira',
    'port said',
    'ismailia',
    'suez',
    'الدقهلية',
    'الغربية',
    'المنوفية',
    'الشرقية',
    'كفر',
    'دمياط',
    'البحيرة',
    'بورسعيد',
    'الإسماعيلية',
    'السويس',
  ])) {
    return Governorate.delta;
  }
  return Governorate
      .upperEgypt; // Fayoum and south, Red Sea, Sinai, Matrouh, New Valley
}

/// Rough region from coordinates when the geocoder has no answer.
@visibleForTesting
Governorate governorateAt(double lat, double lng) {
  if ((lat - 31.2).abs() < 0.35 && (lng - 29.9).abs() < 0.5) {
    return Governorate.alexandria;
  }
  if ((lat - 30.05).abs() < 0.35 && (lng - 31.25).abs() < 0.4) {
    return Governorate.cairoGiza;
  }
  if (lat > 30.3 && lng > 29.9 && lng < 32.6) return Governorate.delta;
  return Governorate.upperEgypt;
}
