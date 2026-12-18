import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Structured error kinds returned by [LocationService.getCurrentPosition].
enum LocationErrorKind {
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  timeout,
  unavailable,
}

/// Immutable result wrapper for GPS lookups without throwing across UI layers.
@immutable
final class LocationResult {
  const LocationResult.success({
    required this.coordinates,
    this.accuracyMeters,
  })  : errorKind = null,
        errorMessage = null;

  const LocationResult.failure({
    required this.errorKind,
    required this.errorMessage,
  })  : coordinates = null,
        accuracyMeters = null;

  final LatLng? coordinates;
  final double? accuracyMeters;
  final LocationErrorKind? errorKind;
  final String? errorMessage;

  bool get isSuccess => coordinates != null;
}

/// Contract for fetching the device's current GPS coordinates.
abstract interface class LocationService {
  Future<LocationResult> getCurrentPosition();
}

/// Production [LocationService] powered by `geolocator`.
class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService({
    this.timeout = const Duration(seconds: 10),
  });

  final Duration timeout;

  @override
  Future<LocationResult> getCurrentPosition() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return const LocationResult.failure(
          errorKind: LocationErrorKind.serviceDisabled,
          errorMessage: 'Геолокация выключена. Включите GPS в настройках телефона.',
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied) {
        return const LocationResult.failure(
          errorKind: LocationErrorKind.permissionDenied,
          errorMessage: 'Доступ к геолокации отклонён. Можно выбрать точку вручную на карте.',
        );
      }

      if (permission == LocationPermission.deniedForever) {
        return const LocationResult.failure(
          errorKind: LocationErrorKind.permissionDeniedForever,
          errorMessage:
              'Доступ к GPS запрещён в настройках. Разрешите геолокацию для «Бананады».',
        );
      }

      if (permission == LocationPermission.unableToDetermine) {
        return const LocationResult.failure(
          errorKind: LocationErrorKind.unavailable,
          errorMessage: 'Не удалось определить статус разрешения GPS.',
        );
      }

      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: timeout,
          ),
        );
        return LocationResult.success(
          coordinates: LatLng(pos.latitude, pos.longitude),
          accuracyMeters: pos.accuracy,
        );
      } on TimeoutException {
        final lastKnown = await Geolocator.getLastKnownPosition();
        if (lastKnown != null) {
          return LocationResult.success(
            coordinates: LatLng(lastKnown.latitude, lastKnown.longitude),
            accuracyMeters: lastKnown.accuracy,
          );
        }
        return const LocationResult.failure(
          errorKind: LocationErrorKind.timeout,
          errorMessage: 'Не удалось поймать сигнал GPS. Попробуйте выйти на открытое место.',
        );
      }
    } catch (_) {
      return const LocationResult.failure(
        errorKind: LocationErrorKind.unavailable,
        errorMessage: 'Геолокация сейчас недоступна на этом устройстве.',
      );
    }
  }
}
