import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import '../../models/app_models.dart';
import '../../services/routing_service.dart';

class _CachedDriverRoute {
  final LatLng start;
  final LatLng destination;
  final RouteResult route;

  const _CachedDriverRoute({
    required this.start,
    required this.destination,
    required this.route,
  });
}

class AdminMapScreen extends StatefulWidget {
  final bool readOnlyMode;

  const AdminMapScreen({
    super.key,
    this.readOnlyMode = false,
  });

  @override
  State<AdminMapScreen> createState() => _AdminMapScreenState();
}

class _AdminMapScreenState extends State<AdminMapScreen> {
  final MapController _mapController = MapController();
  final Distance _distanceCalc = const Distance();

  double _currentZoom = 12.0;
  String? _selectedDriverUid;

  final Map<String, _CachedDriverRoute> _routeCache = {};
  final Set<String> _fetchingDriverIds = {};

  static const LatLng _defaultCenter = LatLng(-6.200000, 106.816666);

  Color _markerColor(ActiveDriverModel driver) {
    if (driver.hasIssue || driver.status == 'Kendala') {
      return Colors.red.shade700;
    }
    if (driver.status == DeliveryStatus.arrived) {
      return Colors.orange.shade700;
    }
    return Colors.green.shade700; // Dalam Perjalanan
  }

  String _statusLabel(ActiveDriverModel driver) {
    if (driver.hasIssue || driver.status == 'Kendala') {
      return 'Kendala (${driver.issueType ?? "Darurat"})';
    }
    return driver.status;
  }

  String _formatUpdated(DateTime? dt) {
    if (dt == null) return 'Baru saja';
    final formatted = DateFormat('dd/MM/yyyy HH:mm:ss').format(dt);
    final diff = DateTime.now().difference(dt);
    final secs = diff.inSeconds < 0 ? 0 : diff.inSeconds;
    if (secs < 60) return '$formatted ($secs dtk lalu)';
    if (diff.inMinutes < 60) return '$formatted (${diff.inMinutes} mnt lalu)';
    return '$formatted (${diff.inHours} jam lalu)';
  }

  void _ensureRoutesFetched(List<ActiveDriverModel> drivers) {
    for (final driver in drivers) {
      if (!driver.hasDestination) continue;
      final start = LatLng(driver.latitude, driver.longitude);
      final dest = LatLng(driver.destinationLat!, driver.destinationLng!);

      final cached = _routeCache[driver.driverUid];
      final bool needsRefresh;
      if (cached == null) {
        needsRefresh = true;
      } else {
        final movedStart =
            _distanceCalc.as(LengthUnit.Meter, cached.start, start);
        final movedDest =
            _distanceCalc.as(LengthUnit.Meter, cached.destination, dest);
        needsRefresh = movedStart > 100 || movedDest > 20;
      }

      if (needsRefresh && !_fetchingDriverIds.contains(driver.driverUid)) {
        _fetchingDriverIds.add(driver.driverUid);
        RoutingService.fetchRoute(start, dest).then((routeResult) {
          _fetchingDriverIds.remove(driver.driverUid);
          if (!mounted) return;
          setState(() {
            _routeCache[driver.driverUid] = _CachedDriverRoute(
              start: start,
              destination: dest,
              route: routeResult,
            );
          });
        });
      }
    }
  }

  void _focusOn(LatLng point, {double zoom = 15.0, String? driverUid}) {
    setState(() {
      _currentZoom = zoom;
      if (driverUid != null) {
        _selectedDriverUid = driverUid;
      }
    });
    _mapController.move(point, zoom);
  }

  void _showDriverBottomSheet(ActiveDriverModel driver) {
    final badgeColor = _markerColor(driver);
    final cachedRoute = _routeCache[driver.driverUid]?.route;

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
              const SizedBox(height: 14),
              Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: badgeColor.withOpacity(0.14),
                    child: Icon(
                      driver.hasIssue || driver.status == 'Kendala'
                          ? Icons.warning_rounded
                          : Icons.local_shipping_rounded,
                      color: badgeColor,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          driver.driverName,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 17,
                            color: Color(0xFF1E3A5F),
                          ),
                        ),
                        Text(
                          '${driver.plateNumber} • ${driver.vehicleType}',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey.shade700,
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
                      color: badgeColor.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _statusLabel(driver),
                      style: TextStyle(
                        color: badgeColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 22),
              _SheetInfoRow(
                icon: Icons.apartment_rounded,
                label: 'Proyek Tujuan',
                value: driver.projectName,
              ),
              const SizedBox(height: 8),
              if (cachedRoute != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.blue.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.route_rounded,
                          color: Colors.blue.shade700, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Sisa Jarak: ${cachedRoute.distanceKm.toStringAsFixed(1)} km • '
                          'Estimasi Tiba: ${cachedRoute.durationMinutes} menit'
                          '${cachedRoute.isFallback ? " (Garis lurus)" : ""}',
                          style: TextStyle(
                            color: Colors.blue.shade900,
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              _SheetInfoRow(
                icon: Icons.access_time_rounded,
                label: 'Update GPS Terakhir',
                value: _formatUpdated(driver.lastUpdated),
              ),
              const SizedBox(height: 8),
              _SheetInfoRow(
                icon: Icons.location_on_outlined,
                label: 'Koordinat Armada',
                value:
                    '${driver.latitude.toStringAsFixed(6)}, ${driver.longitude.toStringAsFixed(6)}',
              ),
              if ((driver.hasIssue || driver.status == 'Kendala') &&
                  (driver.issueNote ?? '').isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Text(
                    'Kendala: ${driver.issueNote}',
                    style: TextStyle(
                      color: Colors.red.shade900,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  _focusOn(
                    LatLng(driver.latitude, driver.longitude),
                    zoom: 16,
                    driverUid: driver.driverUid,
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E3A5F),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.center_focus_strong_rounded),
                label: const Text('Pusatkan Peta ke Armada Ini'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeStream = FirebaseFirestore.instance
        .collection('active_drivers')
        .where('status', whereIn: [
          DeliveryStatus.onTheWay,
          DeliveryStatus.arrived,
          'Kendala',
        ])
        .snapshots();

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: activeStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'Gagal memuat peta armada: ${snapshot.error}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        final drivers = (snapshot.data?.docs ?? [])
            .map(ActiveDriverModel.fromFirestore)
            .whereType<ActiveDriverModel>()
            .toList();

        if (drivers.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _ensureRoutesFetched(drivers);
            }
          });
        }

        final ActiveDriverModel? focusedDriver = drivers.isEmpty
            ? null
            : drivers.firstWhere(
                (d) => d.driverUid == _selectedDriverUid,
                orElse: () => drivers.first,
              );
        final RouteResult? focusedRoute = focusedDriver != null
            ? _routeCache[focusedDriver.driverUid]?.route
            : null;

        final List<Polyline> polylines = [];
        final List<Marker> destinationMarkers = [];

        for (final driver in drivers) {
          if (!driver.hasDestination) continue;
          final destPoint =
              LatLng(driver.destinationLat!, driver.destinationLng!);

          final cached = _routeCache[driver.driverUid]?.route;
          if (cached != null) {
            polylines.add(
              Polyline(
                points: cached.points,
                color: Colors.blue.shade700,
                strokeWidth: 4.5,
                pattern: cached.isFallback
                    ? StrokePattern.dashed(segments: const [12.0, 8.0])
                    : const StrokePattern.solid(),
              ),
            );
          }

          destinationMarkers.add(
            Marker(
              point: destPoint,
              width: 44,
              height: 44,
              alignment: Alignment.topCenter,
              child: Tooltip(
                message: 'Tujuan: ${driver.projectName}',
                child: Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade700,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.25),
                        blurRadius: 4,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.flag_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
              ),
            ),
          );
        }

        final driverMarkers = drivers.map((driver) {
          final color = _markerColor(driver);
          return Marker(
            point: LatLng(driver.latitude, driver.longitude),
            width: 118,
            height: 74,
            alignment: Alignment.topCenter,
            child: GestureDetector(
              onTap: () {
                setState(() => _selectedDriverUid = driver.driverUid);
                _showDriverBottomSheet(driver);
              },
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
                          color: Colors.black.withOpacity(0.22),
                          blurRadius: 4,
                        ),
                      ],
                    ),
                    child: Text(
                      driver.plateNumber,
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
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.28),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                    child: Icon(
                      driver.hasIssue || driver.status == 'Kendala'
                          ? Icons.warning_rounded
                          : Icons.local_shipping_rounded,
                      color: Colors.white,
                      size: 19,
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList();

        return Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: drivers.isNotEmpty
                    ? LatLng(drivers.first.latitude, drivers.first.longitude)
                    : _defaultCenter,
                initialZoom: _currentZoom,
                onPositionChanged: (camera, _) {
                  _currentZoom = camera.zoom;
                },
              ),
              children: [
                TileLayer(
                  urlTemplate:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.arista.material_tracker',
                ),
                if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
                MarkerLayer(
                  markers: [...destinationMarkers, ...driverMarkers],
                ),
              ],
            ),

            // Header Status + Legenda Warna Pin + Badge ETA Rute Terfokus
            Positioned(
              top: 10,
              left: 10,
              right: 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    elevation: 3,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.sensors_rounded,
                                size: 19,
                                color: drivers.isNotEmpty
                                    ? Colors.green.shade700
                                    : Colors.grey.shade600,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  drivers.isEmpty
                                      ? 'Belum ada armada aktif di peta.'
                                      : '${drivers.length} Armada aktif terpantau real-time',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              if (widget.readOnlyMode)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.blueGrey.shade100,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Text(
                                    'Read-Only',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 12,
                            runSpacing: 4,
                            children: [
                              _LegendDot(
                                color: Colors.green.shade700,
                                label: 'Dalam Perjalanan',
                              ),
                              _LegendDot(
                                color: Colors.orange.shade700,
                                label: 'Tiba di Lokasi',
                              ),
                              _LegendDot(
                                color: Colors.red.shade700,
                                label: 'Kendala',
                              ),
                              _LegendDot(
                                color: Colors.blue.shade700,
                                label: 'Tujuan & Rute',
                              ),
                            ],
                          ),
                          if (focusedDriver != null && focusedRoute != null) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.blue.shade50,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.blue.shade200),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.route_rounded,
                                    size: 16,
                                    color: Colors.blue.shade800,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '${focusedDriver.plateNumber}: '
                                      'Sisa Jarak ${focusedRoute.distanceKm.toStringAsFixed(1)} km • '
                                      'ETA ${focusedRoute.durationMinutes} mnt'
                                      '${focusedRoute.isFallback ? " (Fallback)" : ""}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.blue.shade900,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (drivers.isNotEmpty)
                    SizedBox(
                      height: 42,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: drivers.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final driver = drivers[index];
                          final color = _markerColor(driver);
                          return ActionChip(
                            backgroundColor: Colors.white,
                            elevation: 2,
                            avatar: Icon(Icons.circle, size: 12, color: color),
                            label: Text(
                              '${driver.driverName} (${driver.plateNumber})',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onPressed: () => _focusOn(
                              LatLng(driver.latitude, driver.longitude),
                              zoom: 15.5,
                              driverUid: driver.driverUid,
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),

            // Kontrol Zoom
            Positioned(
              right: 12,
              bottom: 18,
              child: Column(
                children: [
                  FloatingActionButton.small(
                    heroTag: '${widget.readOnlyMode}_zoom_in',
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF1E3A5F),
                    onPressed: () {
                      final next = (_currentZoom + 1).clamp(3.0, 18.0);
                      _focusOn(_mapController.camera.center, zoom: next);
                    },
                    child: const Icon(Icons.add),
                  ),
                  const SizedBox(height: 8),
                  FloatingActionButton.small(
                    heroTag: '${widget.readOnlyMode}_zoom_out',
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF1E3A5F),
                    onPressed: () {
                      final next = (_currentZoom - 1).clamp(3.0, 18.0);
                      _focusOn(_mapController.camera.center, zoom: next);
                    },
                    child: const Icon(Icons.remove),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({
    required this.color,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 10, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }
}

class _SheetInfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _SheetInfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Colors.grey.shade600),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
              ),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
