import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

class DeviceLocationFix {
  const DeviceLocationFix({
    required this.latitude,
    required this.longitude,
    required this.label,
    this.accuracyMeters,
  });

  final double latitude;
  final double longitude;
  final String label;
  final double? accuracyMeters;
}

class DeviceLocationException implements Exception {
  const DeviceLocationException(
    this.message, {
    this.serviceDisabled = false,
    this.permanentlyDenied = false,
  });

  final String message;
  final bool serviceDisabled;
  final bool permanentlyDenied;

  @override
  String toString() => message;
}

/// Reads the phone or browser location and turns it into a delivery label.
class DeviceLocationService {
  DeviceLocationService({this._geocoding});

  static const _settingsChannel = MethodChannel('bfc/location_settings');

  final Geocoding? _geocoding;

  Future<DeviceLocationFix> capture({bool requestPermission = true}) async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && requestPermission) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const DeviceLocationException(
        'Location permission is required to use BFC.',
      );
    }
    if (permission == LocationPermission.deniedForever) {
      throw const DeviceLocationException(
        'Location permission is blocked. Enable it in app settings.',
        permanentlyDenied: true,
      );
    }

    var serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled && requestPermission) {
      serviceEnabled = await promptEnableLocationService();
    }
    if (!serviceEnabled) {
      throw const DeviceLocationException(
        'Turn on location services to use BFC.',
        serviceDisabled: true,
      );
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 20),
      ),
    );
    final label = await _labelFor(position.latitude, position.longitude);
    return DeviceLocationFix(
      latitude: position.latitude,
      longitude: position.longitude,
      label: label,
      accuracyMeters: position.accuracy,
    );
  }

  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();

  /// Shows the system location-enable dialog when the phone GPS switch is off.
  Future<bool> promptEnableLocationService() async {
    if (kIsWeb) {
      return Geolocator.isLocationServiceEnabled();
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final enabled = await _settingsChannel.invokeMethod<bool>(
          'promptEnableLocation',
        );
        if (enabled == true) return true;
        return await Geolocator.isLocationServiceEnabled();
      } catch (_) {}
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      await Geolocator.openLocationSettings();
    }
    return Geolocator.isLocationServiceEnabled();
  }

  Future<String> _labelFor(double lat, double lng) async {
    try {
      final geocoding = _geocoding ?? Geocoding();
      final marks = await geocoding.placemarkFromCoordinates(lat, lng);
      if (marks.isNotEmpty) {
        final label = formatPlacemark(marks.first);
        if (label.isNotEmpty) return label;
      }
    } catch (_) {}
    return 'Current location (${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)})';
  }
}

String formatPlacemark(Placemark mark) {
  final parts = <String>[];
  void add(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return;
    if (parts.any((part) => part.toLowerCase() == text.toLowerCase())) return;
    parts.add(text);
  }

  add(mark.street);
  add(mark.subLocality);
  add(mark.locality);
  add(mark.subAdministrativeArea);
  add(mark.administrativeArea);
  return parts.join(', ');
}
