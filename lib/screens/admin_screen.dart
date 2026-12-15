import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  final MapController _mapController = MapController();
  double _currentZoom = 12.0;

  // Titik awal default (Jakarta Pusat) sebelum kamera diarahkan ke driver aktif
  static const LatLng _defaultCenter = LatLng(-6.200000, 106.816666);

  String _formatTimestamp(dynamic lastUpdated) {
    if (lastUpdated is! Timestamp) {
      return 'Baru saja (menunggu sinkron server)';
    }

    final dt = lastUpdated.toDate().toLocal();
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final yyyy = dt.year.toString();
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');

    final diff = DateTime.now().difference(dt);
    String relative;
    if (diff.inSeconds < 60) {
      relative = '${diff.inSeconds < 0 ? 0 : diff.inSeconds} detik lalu';
    } else if (diff.inMinutes < 60) {
      relative = '${diff.inMinutes} menit lalu';
    } else {
      relative = '${diff.inHours} jam lalu';
    }

    return '$dd/$mm/$yyyy $hh:$min:$ss ($relative)';
  }

  void _focusOnLocation(LatLng target, {double zoom = 15.0}) {
    setState(() {
      _currentZoom = zoom;
    });
    _mapController.move(target, zoom);
  }

  void _zoomIn() {
    final nextZoom = (_currentZoom + 1.0).clamp(3.0, 18.0);
    setState(() {
      _currentZoom = nextZoom;
    });
    _mapController.move(_mapController.camera.center, nextZoom);
  }

  void _zoomOut() {
    final nextZoom = (_currentZoom - 1.0).clamp(3.0, 18.0);
    setState(() {
      _currentZoom = nextZoom;
    });
    _mapController.move(_mapController.camera.center, nextZoom);
  }

  void _showDriverDetailSheet({
    required String driverName,
    required String plateNumber,
    required double latitude,
    required double longitude,
    required dynamic lastUpdated,
  }) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E3A5F).withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.local_shipping_rounded,
                      color: Color(0xFF1E3A5F),
                      size: 30,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          driverName,
                          style: const TextStyle(
                            fontSize: 18,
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
                            color: const Color(0xFFF59E0B).withOpacity(0.2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            plateNumber,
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
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.green.shade100,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'Aktif',
                      style: TextStyle(
                        color: Colors.green.shade800,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),
              _DetailInfoTile(
                icon: Icons.access_time_rounded,
                label: 'Update Terakhir',
                value: _formatTimestamp(lastUpdated),
              ),
              const SizedBox(height: 10),
              _DetailInfoTile(
                icon: Icons.location_on_outlined,
                label: 'Koordinat GPS',
                value:
                    '${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)}',
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  _focusOnLocation(LatLng(latitude, longitude), zoom: 16.0);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E3A5F),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.center_focus_strong_rounded),
                label: const Text('Pusatkan Peta ke Driver Ini'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeDriversStream = FirebaseFirestore.instance
        .collection('active_drivers')
        .where('status', isEqualTo: 'delivering')
        .snapshots();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Monitoring Armada Real-Time'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: activeDriversStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.cloud_off_rounded,
                        size: 52, color: Colors.red.shade400),
                    const SizedBox(height: 12),
                    const Text(
                      'Gagal memuat data dari Firestore',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${snapshot.error}',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade700),
                    ),
                  ],
                ),
              ),
            );
          }

          final docs = snapshot.data?.docs ?? [];
          final List<Map<String, dynamic>> activeDrivers = [];
          final List<Marker> markers = [];

          for (final doc in docs) {
            final data = doc.data();
            final lat = (data['latitude'] as num?)?.toDouble();
            final lng = (data['longitude'] as num?)?.toDouble();
            if (lat == null || lng == null) continue;

            final driverName =
                (data['driverName'] as String?) ?? 'Driver Tanpa Nama';
            final plateNumber = (data['plateNumber'] as String?) ?? '-';
            final lastUpdated = data['lastUpdated'];
            final point = LatLng(lat, lng);

            activeDrivers.add({
              'driverName': driverName,
              'plateNumber': plateNumber,
              'point': point,
              'lastUpdated': lastUpdated,
            });

            markers.add(
              Marker(
                point: point,
                width: 110,
                height: 74,
                alignment: Alignment.topCenter,
                child: GestureDetector(
                  onTap: () => _showDriverDetailSheet(
                    driverName: driverName,
                    plateNumber: plateNumber,
                    latitude: lat,
                    longitude: lng,
                    lastUpdated: lastUpdated,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E3A5F),
                          borderRadius: BorderRadius.circular(6),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.25),
                              blurRadius: 4,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Text(
                          plateNumber,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.3),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.local_shipping_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          return Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: activeDrivers.isNotEmpty
                      ? activeDrivers.first['point'] as LatLng
                      : _defaultCenter,
                  initialZoom: _currentZoom,
                  onPositionChanged: (camera, hasGesture) {
                    _currentZoom = camera.zoom;
                  },
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.arista.material_tracker',
                  ),
                  MarkerLayer(markers: markers),
                ],
              ),

              // Banner Status Armada Aktif di Bagian Atas Peta
              Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      elevation: 4,
                      color: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.sensors_rounded,
                              color: activeDrivers.isNotEmpty
                                  ? Colors.green.shade700
                                  : Colors.grey.shade600,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                snapshot.connectionState ==
                                        ConnectionState.waiting
                                    ? 'Menghubungkan ke server pelacakan...'
                                    : activeDrivers.isEmpty
                                        ? 'Belum ada driver yang sedang mengirim material.'
                                        : '${activeDrivers.length} Driver sedang dalam pengiriman',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            if (activeDrivers.isNotEmpty)
                              IconButton(
                                tooltip: 'Pusatkan ke driver pertama',
                                icon: const Icon(
                                  Icons.my_location_rounded,
                                  color: Color(0xFF1E3A5F),
                                ),
                                onPressed: () {
                                  _focusOnLocation(
                                    activeDrivers.first['point'] as LatLng,
                                    zoom: 14.5,
                                  );
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (activeDrivers.isNotEmpty)
                      SizedBox(
                        height: 44,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          itemCount: activeDrivers.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            final item = activeDrivers[index];
                            return ActionChip(
                              avatar: const Icon(
                                Icons.local_shipping_rounded,
                                size: 16,
                                color: Color(0xFF1E3A5F),
                              ),
                              backgroundColor: Colors.white,
                              elevation: 2,
                              label: Text(
                                '${item['driverName']} (${item['plateNumber']})',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              onPressed: () {
                                _focusOnLocation(
                                  item['point'] as LatLng,
                                  zoom: 15.5,
                                );
                              },
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),

              // Tombol Zoom In / Zoom Out di Kanan Bawah
              Positioned(
                right: 14,
                bottom: 24,
                child: Column(
                  children: [
                    FloatingActionButton.small(
                      heroTag: 'zoom_in',
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF1E3A5F),
                      onPressed: _zoomIn,
                      child: const Icon(Icons.add),
                    ),
                    const SizedBox(height: 8),
                    FloatingActionButton.small(
                      heroTag: 'zoom_out',
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF1E3A5F),
                      onPressed: _zoomOut,
                      child: const Icon(Icons.remove),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DetailInfoTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _DetailInfoTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: Colors.grey.shade600),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
