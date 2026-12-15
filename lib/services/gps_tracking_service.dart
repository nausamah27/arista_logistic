import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import '../models/app_models.dart';

class GpsPermissionResult {
  final bool granted;
  final String? errorMessage;
  final bool isServiceDisabled;
  final bool isDeniedForever;

  const GpsPermissionResult({
    required this.granted,
    this.errorMessage,
    this.isServiceDisabled = false,
    this.isDeniedForever = false,
  });
}

class GpsTrackingService {
  GpsTrackingService._internal();
  static final GpsTrackingService instance = GpsTrackingService._internal();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  final ValueNotifier<bool> isTracking = ValueNotifier<bool>(false);
  final ValueNotifier<Position?> lastPosition = ValueNotifier<Position?>(null);
  final ValueNotifier<DateTime?> lastSyncedAt = ValueNotifier<DateTime?>(null);
  final ValueNotifier<String?> trackingError = ValueNotifier<String?>(null);

  StreamSubscription<Position>? _positionSubscription;
  String? _activeDeliveryId;
  String? _activeDriverUid;
  bool _hasActiveIssue = false;

  String? get activeDeliveryId => _activeDeliveryId;

  Future<GpsPermissionResult> checkAndRequestPermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return const GpsPermissionResult(
        granted: false,
        isServiceDisabled: true,
        errorMessage:
            'GPS perangkat mati. Aktifkan layanan lokasi (GPS) terlebih dahulu.',
      );
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied) {
      return const GpsPermissionResult(
        granted: false,
        errorMessage:
            'Izin lokasi ditolak. Aplikasi membutuhkan akses GPS untuk mengirim posisi pengiriman.',
      );
    }

    if (permission == LocationPermission.deniedForever) {
      return const GpsPermissionResult(
        granted: false,
        isDeniedForever: true,
        errorMessage:
            'Izin lokasi ditolak permanen. Buka Pengaturan Aplikasi untuk mengaktifkan izin lokasi.',
      );
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final notifStatus = await ph.Permission.notification.status;
      if (notifStatus.isDenied) {
        await ph.Permission.notification.request();
      }
    }

    return const GpsPermissionResult(granted: true);
  }

  LocationSettings _buildLocationSettings() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 5),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Arista Live Tracking Aktif',
          notificationText: 'Mengirim posisi armada ke pusat logistik...',
          enableWakeLock: true,
        ),
      );
    }

    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 0,
    );
  }

  Future<GpsPermissionResult> startTracking({
    required AppUser driver,
    required DeliveryModel delivery,
  }) async {
    final permissionResult = await checkAndRequestPermission();
    if (!permissionResult.granted) {
      trackingError.value = permissionResult.errorMessage;
      return permissionResult;
    }

    await _positionSubscription?.cancel();
    _positionSubscription = null;

    _activeDeliveryId = delivery.id;
    _activeDriverUid = driver.uid;
    _hasActiveIssue = delivery.hasIssue;
    trackingError.value = null;

    try {
      final initialPosition = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      await _writeActiveDriverPosition(
        driver: driver,
        delivery: delivery,
        position: initialPosition,
        status: delivery.hasIssue ? 'Kendala' : DeliveryStatus.onTheWay,
      );

      _positionSubscription = Geolocator.getPositionStream(
        locationSettings: _buildLocationSettings(),
      ).listen(
        (Position position) async {
          try {
            await _writeActiveDriverPosition(
              driver: driver,
              delivery: delivery,
              position: position,
              status: _hasActiveIssue ? 'Kendala' : DeliveryStatus.onTheWay,
            );
            trackingError.value = null;
          } catch (e) {
            trackingError.value = 'Gagal mengirim lokasi ke server: $e';
          }
        },
        onError: (Object error) {
          trackingError.value = 'Error stream GPS: $error';
        },
      );

      isTracking.value = true;
      return const GpsPermissionResult(granted: true);
    } catch (e) {
      trackingError.value = 'Gagal mengaktifkan GPS: $e';
      isTracking.value = false;
      return GpsPermissionResult(
        granted: false,
        errorMessage: 'Gagal mendapatkan lokasi GPS awal: $e',
      );
    }
  }

  Future<void> _writeActiveDriverPosition({
    required AppUser driver,
    required DeliveryModel delivery,
    required Position position,
    required String status,
  }) async {
    await _firestore.collection('active_drivers').doc(driver.uid).set({
      'driverUid': driver.uid,
      'driverName': driver.name,
      'plateNumber': driver.plateNumber,
      'vehicleType': driver.vehicleType,
      'deliveryId': delivery.id,
      'deliveryCode': delivery.deliveryCode,
      'projectName': delivery.projectName,
      'latitude': position.latitude,
      'longitude': position.longitude,
      if (delivery.destinationLat != null)
        'destinationLat': delivery.destinationLat,
      if (delivery.destinationLng != null)
        'destinationLng': delivery.destinationLng,
      'status': status,
      'hasIssue': _hasActiveIssue,
      if (_hasActiveIssue && delivery.latestIssueType != null)
        'issueType': delivery.latestIssueType,
      if (_hasActiveIssue && delivery.latestIssueNote != null)
        'issueNote': delivery.latestIssueNote,
      'lastUpdated': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    lastPosition.value = position;
    lastSyncedAt.value = DateTime.now();
  }

  /// Hentikan stream GPS saat status menjadi "Tiba di Lokasi",
  /// namun tetap pertahankan pin berwarna oranye (atau merah jika ada kendala) di peta Admin.
  Future<void> stopStreamForArrival({
    required AppUser driver,
    required DeliveryModel delivery,
  }) async {
    await _positionSubscription?.cancel();
    _positionSubscription = null;
    isTracking.value = false;
    _hasActiveIssue = delivery.hasIssue;

    Position? position = lastPosition.value;
    if (position == null) {
      final perm = await checkAndRequestPermission();
      if (perm.granted) {
        try {
          position = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
            ),
          );
        } catch (_) {}
      }
    }

    final Map<String, dynamic> payload = {
      'driverUid': driver.uid,
      'driverName': driver.name,
      'plateNumber': driver.plateNumber,
      'vehicleType': driver.vehicleType,
      'deliveryId': delivery.id,
      'deliveryCode': delivery.deliveryCode,
      'projectName': delivery.projectName,
      if (delivery.destinationLat != null)
        'destinationLat': delivery.destinationLat,
      if (delivery.destinationLng != null)
        'destinationLng': delivery.destinationLng,
      'status': delivery.hasIssue ? 'Kendala' : DeliveryStatus.arrived,
      'hasIssue': delivery.hasIssue,
      'lastUpdated': FieldValue.serverTimestamp(),
    };

    if (position != null) {
      payload['latitude'] = position.latitude;
      payload['longitude'] = position.longitude;
      lastPosition.value = position;
    }

    await _firestore
        .collection('active_drivers')
        .doc(driver.uid)
        .set(payload, SetOptions(merge: true));
    lastSyncedAt.value = DateTime.now();
  }

  /// Tandai kendala aktif agar pin di peta Admin langsung berubah merah.
  Future<void> reportIssueLocation({
    required AppUser driver,
    required DeliveryModel delivery,
    required String issueType,
    required String issueNote,
  }) async {
    _hasActiveIssue = true;

    Position? position = lastPosition.value;
    if (position == null) {
      final perm = await checkAndRequestPermission();
      if (perm.granted) {
        try {
          position = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
            ),
          );
        } catch (_) {}
      }
    }

    final Map<String, dynamic> payload = {
      'driverUid': driver.uid,
      'driverName': driver.name,
      'plateNumber': driver.plateNumber,
      'vehicleType': driver.vehicleType,
      'deliveryId': delivery.id,
      'deliveryCode': delivery.deliveryCode,
      'projectName': delivery.projectName,
      if (delivery.destinationLat != null)
        'destinationLat': delivery.destinationLat,
      if (delivery.destinationLng != null)
        'destinationLng': delivery.destinationLng,
      'status': 'Kendala',
      'hasIssue': true,
      'issueType': issueType,
      'issueNote': issueNote,
      'lastUpdated': FieldValue.serverTimestamp(),
    };

    if (position != null) {
      payload['latitude'] = position.latitude;
      payload['longitude'] = position.longitude;
      lastPosition.value = position;
    }

    await _firestore
        .collection('active_drivers')
        .doc(driver.uid)
        .set(payload, SetOptions(merge: true));
  }

  /// Hentikan stream GPS sepenuhnya dan set status armada ke offline saat Selesai / Logout.
  Future<void> stopTrackingAndSetOffline(String driverUid) async {
    await _positionSubscription?.cancel();
    _positionSubscription = null;
    isTracking.value = false;
    _activeDeliveryId = null;
    _activeDriverUid = null;
    _hasActiveIssue = false;

    try {
      await _firestore.collection('active_drivers').doc(driverUid).set({
        'driverUid': driverUid,
        'status': 'offline',
        'hasIssue': false,
        'lastUpdated': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<void> disposeOnLogout() async {
    final uid = _activeDriverUid;
    if (uid != null) {
      await stopTrackingAndSetOffline(uid);
    } else {
      await _positionSubscription?.cancel();
      _positionSubscription = null;
      isTracking.value = false;
    }
  }
}
