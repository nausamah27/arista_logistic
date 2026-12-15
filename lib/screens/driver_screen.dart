import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

class DriverScreen extends StatefulWidget {
  final String driverName;
  final String plateNumber;

  const DriverScreen({
    super.key,
    required this.driverName,
    required this.plateNumber,
  });

  @override
  State<DriverScreen> createState() => _DriverScreenState();
}

class _DriverScreenState extends State<DriverScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  StreamSubscription<Position>? _positionSubscription;
  bool _isDelivering = false;
  bool _isProcessing = false;

  Position? _currentPosition;
  DateTime? _lastSyncedAt;
  String? _statusMessage;
  bool _isErrorState = false;
  bool _showOpenLocationSettings = false;
  bool _showOpenAppSettings = false;

  String get _driverDocId {
    final normalizedPlate = widget.plateNumber
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]+'), '_');
    return 'driver_$normalizedPlate';
  }

  @override
  void initState() {
    super.initState();
    _checkInitialGpsStatus();
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    super.dispose();
  }

  Future<void> _checkInitialGpsStatus() async {
    await _ensureLocationPermission(requestIfDenied: true);
  }

  Future<bool> _ensureLocationPermission({bool requestIfDenied = true}) async {
    setState(() {
      _showOpenLocationSettings = false;
      _showOpenAppSettings = false;
    });

    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (!mounted) return false;
      setState(() {
        _isErrorState = true;
        _showOpenLocationSettings = true;
        _statusMessage =
            'GPS perangkat dalam keadaan mati. Aktifkan layanan lokasi (GPS) terlebih dahulu.';
      });
      return false;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && requestIfDenied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied) {
      if (!mounted) return false;
      setState(() {
        _isErrorState = true;
        _statusMessage =
            'Izin lokasi ditolak. Aplikasi membutuhkan akses lokasi untuk mengirim koordinat GPS.';
      });
      return false;
    }

    if (permission == LocationPermission.deniedForever) {
      if (!mounted) return false;
      setState(() {
        _isErrorState = true;
        _showOpenAppSettings = true;
        _statusMessage =
            'Izin lokasi ditolak secara permanen. Buka Pengaturan Aplikasi untuk mengaktifkan izin lokasi.';
      });
      return false;
    }

    // Minta izin notifikasi di Android 13+ agar notifikasi foreground service tampil
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final notifStatus = await ph.Permission.notification.status;
      if (notifStatus.isDenied) {
        await ph.Permission.notification.request();
      }
    }

    if (!mounted) return true;
    setState(() {
      _isErrorState = false;
      _statusMessage =
          'GPS aktif dan izin lokasi siap. Tekan tombol di bawah untuk memulai pengiriman.';
    });
    return true;
  }

  LocationSettings _buildLocationSettings() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 5),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Pengiriman Material Aktif',
          notificationText:
              'Live GPS Tracking berjalan — posisi Anda dipantau secara real-time.',
          enableWakeLock: true,
        ),
      );
    }

    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 0,
    );
  }

  Future<void> _saveLocationToFirestore(
    Position position, {
    required String status,
  }) async {
    await _firestore.collection('active_drivers').doc(_driverDocId).set({
      'driverName': widget.driverName,
      'plateNumber': widget.plateNumber,
      'latitude': position.latitude,
      'longitude': position.longitude,
      'status': status,
      'lastUpdated': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    if (!mounted) return;
    setState(() {
      _currentPosition = position;
      _lastSyncedAt = DateTime.now();
    });
  }

  Future<void> _startDeliveryTracking() async {
    if (_isProcessing || _isDelivering) return;

    setState(() {
      _isProcessing = true;
    });

    try {
      final hasPermission =
          await _ensureLocationPermission(requestIfDenied: true);
      if (!hasPermission) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(_statusMessage ?? 'Gagal mengakses lokasi GPS.'),
              backgroundColor: Colors.red.shade700,
            ),
          );
        }
        return;
      }

      // Ambil posisi awal segera saat tombol Mulai ditekan
      final initialPosition = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      await _saveLocationToFirestore(initialPosition, status: 'delivering');

      // Mulai stream lokasi setiap 5 detik
      await _positionSubscription?.cancel();
      _positionSubscription = Geolocator.getPositionStream(
        locationSettings: _buildLocationSettings(),
      ).listen(
        (Position position) async {
          try {
            await _saveLocationToFirestore(position, status: 'delivering');
            if (mounted) {
              setState(() {
                _isErrorState = false;
                _statusMessage =
                    'Live tracking aktif — lokasi dikirim setiap 5 detik.';
              });
            }
          } catch (e) {
            if (mounted) {
              setState(() {
                _isErrorState = true;
                _statusMessage = 'Gagal mengirim lokasi ke Firestore: $e';
              });
            }
          }
        },
        onError: (Object error) {
          if (mounted) {
            setState(() {
              _isErrorState = true;
              _statusMessage = 'Error stream GPS: $error';
            });
          }
        },
      );

      if (!mounted) return;
      setState(() {
        _isDelivering = true;
        _isErrorState = false;
        _statusMessage =
            'Live tracking aktif — lokasi dikirim setiap 5 detik.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isErrorState = true;
        _statusMessage = 'Gagal memulai pengiriman: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }

  Future<void> _stopDeliveryTracking() async {
    if (_isProcessing) return;

    setState(() {
      _isProcessing = true;
    });

    try {
      await _positionSubscription?.cancel();
      _positionSubscription = null;

      await _firestore.collection('active_drivers').doc(_driverDocId).set({
        'driverName': widget.driverName,
        'plateNumber': widget.plateNumber,
        if (_currentPosition != null) ...{
          'latitude': _currentPosition!.latitude,
          'longitude': _currentPosition!.longitude,
        },
        'status': 'offline',
        'lastUpdated': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      setState(() {
        _isDelivering = false;
        _isErrorState = false;
        _lastSyncedAt = DateTime.now();
        _statusMessage =
            'Pengiriman selesai. Status driver diubah menjadi offline.';
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pengiriman dihentikan. Status Anda sekarang offline.'),
          backgroundColor: Color(0xFF1E3A5F),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isErrorState = true;
        _statusMessage = 'Gagal menghentikan pengiriman: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }

  String _formatTime(DateTime? dt) {
    if (dt == null) return '-';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      appBar: AppBar(
        title: const Text('Panel Driver Pengiriman'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Kartu Identitas Driver
            Card(
              elevation: 2,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E3A5F).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.local_shipping_rounded,
                        size: 34,
                        color: Color(0xFF1E3A5F),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.driverName,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF1E3A5F),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withOpacity(0.18),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'Plat: ${widget.plateNumber}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _isDelivering
                            ? Colors.green.shade100
                            : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.circle,
                            size: 10,
                            color: _isDelivering ? Colors.green : Colors.grey,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _isDelivering ? 'DELIVERING' : 'OFFLINE',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: _isDelivering
                                  ? Colors.green.shade800
                                  : Colors.grey.shade700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Pesan Status GPS & Izin
            if (_statusMessage != null)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _isErrorState
                      ? Colors.red.shade50
                      : (_isDelivering
                          ? Colors.green.shade50
                          : Colors.blue.shade50),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _isErrorState
                        ? Colors.red.shade300
                        : (_isDelivering
                            ? Colors.green.shade300
                            : Colors.blue.shade200),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          _isErrorState
                              ? Icons.error_outline_rounded
                              : (_isDelivering
                                  ? Icons.gps_fixed_rounded
                                  : Icons.info_outline_rounded),
                          color: _isErrorState
                              ? Colors.red.shade700
                              : (_isDelivering
                                  ? Colors.green.shade700
                                  : Colors.blue.shade700),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _statusMessage!,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: _isErrorState
                                  ? Colors.red.shade900
                                  : Colors.black87,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_showOpenLocationSettings || _showOpenAppSettings) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (_showOpenLocationSettings)
                            OutlinedButton.icon(
                              onPressed: () async {
                                await Geolocator.openLocationSettings();
                              },
                              icon: const Icon(Icons.location_on_outlined),
                              label: const Text('Buka Pengaturan GPS'),
                            ),
                          if (_showOpenAppSettings)
                            OutlinedButton.icon(
                              onPressed: () async {
                                await ph.openAppSettings();
                              },
                              icon: const Icon(Icons.settings_outlined),
                              label: const Text('Buka Pengaturan Aplikasi'),
                            ),
                          TextButton.icon(
                            onPressed: _checkInitialGpsStatus,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Cek Ulang'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 16),

            // Kartu Telemetri GPS Terkini
            Card(
              elevation: 2,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.my_location_rounded,
                            color: Color(0xFF1E3A5F), size: 20),
                        SizedBox(width: 8),
                        Text(
                          'Data Koordinat GPS Terkini',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E3A5F),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 22),
                    _TelemetryRow(
                      label: 'Latitude',
                      value: _currentPosition != null
                          ? _currentPosition!.latitude.toStringAsFixed(6)
                          : '-',
                    ),
                    const SizedBox(height: 8),
                    _TelemetryRow(
                      label: 'Longitude',
                      value: _currentPosition != null
                          ? _currentPosition!.longitude.toStringAsFixed(6)
                          : '-',
                    ),
                    const SizedBox(height: 8),
                    _TelemetryRow(
                      label: 'Akurasi',
                      value: _currentPosition != null
                          ? '${_currentPosition!.accuracy.toStringAsFixed(1)} meter'
                          : '-',
                    ),
                    const SizedBox(height: 8),
                    _TelemetryRow(
                      label: 'Sinkron Terakhir',
                      value: _formatTime(_lastSyncedAt),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Tombol Toggle Mulai & Selesai Pengiriman
            if (!_isDelivering)
              ElevatedButton.icon(
                onPressed: _isProcessing ? null : _startDeliveryTracking,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green.shade700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                icon: _isProcessing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.play_circle_fill_rounded, size: 26),
                label: Text(
                  _isProcessing
                      ? 'Mempersiapkan GPS...'
                      : 'Mulai Pengiriman (Live Tracking)',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              )
            else
              ElevatedButton.icon(
                onPressed: _isProcessing ? null : _stopDeliveryTracking,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                icon: _isProcessing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.stop_circle_rounded, size: 26),
                label: Text(
                  _isProcessing ? 'Menghentikan...' : 'Selesai Pengiriman',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TelemetryRow extends StatelessWidget {
  final String label;
  final String value;

  const _TelemetryRow({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Colors.grey.shade600,
            fontSize: 13.5,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
            color: Colors.black87,
          ),
        ),
      ],
    );
  }
}
