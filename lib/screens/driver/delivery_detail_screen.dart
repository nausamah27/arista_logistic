import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:url_launcher/url_launcher.dart';
import '../../models/app_models.dart';
import '../../services/gps_tracking_service.dart';
import '../../services/routing_service.dart';
import 'pod_screen.dart';

class DeliveryDetailScreen extends StatefulWidget {
  final AppUser user;
  final String deliveryId;

  const DeliveryDetailScreen({
    super.key,
    required this.user,
    required this.deliveryId,
  });

  @override
  State<DeliveryDetailScreen> createState() => _DeliveryDetailScreenState();
}

class _DeliveryDetailScreenState extends State<DeliveryDetailScreen> {
  final MapController _routeMapController = MapController();
  final Distance _distanceCalc = const Distance();

  bool _isUpdating = false;
  GpsPermissionResult? _lastPermissionError;

  Position? _previewPosition;
  RouteResult? _routeResult;
  LatLng? _lastRouteStart;
  LatLng? _lastRouteDest;
  bool _isFetchingRoute = false;

  @override
  void initState() {
    super.initState();
    _initPreviewLocation();
    GpsTrackingService.instance.lastPosition.addListener(_onGpsPositionChanged);
  }

  @override
  void dispose() {
    GpsTrackingService.instance.lastPosition
        .removeListener(_onGpsPositionChanged);
    super.dispose();
  }

  void _onGpsPositionChanged() {
    final pos = GpsTrackingService.instance.lastPosition.value;
    if (pos != null && _lastRouteDest != null) {
      _refreshRouteIfNeeded(LatLng(pos.latitude, pos.longitude), _lastRouteDest!);
    }
  }

  Future<void> _initPreviewLocation() async {
    final existing = GpsTrackingService.instance.lastPosition.value;
    if (existing != null) {
      _previewPosition = existing;
      return;
    }

    final perm = await GpsTrackingService.instance.checkAndRequestPermission();
    if (!perm.granted) return;

    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (!mounted) return;
      setState(() {
        _previewPosition = pos;
      });
      if (_lastRouteDest != null) {
        _refreshRouteIfNeeded(
          LatLng(pos.latitude, pos.longitude),
          _lastRouteDest!,
        );
      }
    } catch (_) {}
  }

  void _refreshRouteIfNeeded(LatLng start, LatLng dest) {
    final bool shouldFetch;
    if (_routeResult == null || _lastRouteStart == null || _lastRouteDest == null) {
      shouldFetch = true;
    } else {
      final movedStart = _distanceCalc.as(LengthUnit.Meter, _lastRouteStart!, start);
      final movedDest = _distanceCalc.as(LengthUnit.Meter, _lastRouteDest!, dest);
      shouldFetch = movedStart > 100 || movedDest > 20;
    }

    if (!shouldFetch || _isFetchingRoute) return;

    _isFetchingRoute = true;
    _lastRouteStart = start;
    _lastRouteDest = dest;

    RoutingService.fetchRoute(start, dest).then((result) {
      _isFetchingRoute = false;
      if (!mounted) return;
      setState(() {
        _routeResult = result;
      });
    });
  }

  String _normalizeWhatsAppPhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('0')) {
      return '62${digits.substring(1)}';
    }
    if (digits.startsWith('8')) {
      return '62$digits';
    }
    return digits;
  }

  Future<void> _openWhatsApp(DeliveryModel delivery) async {
    final phone = _normalizeWhatsAppPhone(delivery.recipientPhone);
    if (phone.isEmpty) return;

    final message =
        'Halo ${delivery.recipientName}, saya ${widget.user.name} (${widget.user.plateNumber}) '
        'sedang mengantar material ${delivery.deliveryCode} ke ${delivery.projectName}.';
    final uri = Uri.parse(
      'https://wa.me/$phone?text=${Uri.encodeComponent(message)}',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _startOnTheWay(DeliveryModel delivery) async {
    setState(() {
      _isUpdating = true;
      _lastPermissionError = null;
    });

    try {
      final result = await GpsTrackingService.instance.startTracking(
        driver: widget.user,
        delivery: delivery,
      );

      if (!result.granted) {
        if (!mounted) return;
        setState(() {
          _lastPermissionError = result;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.errorMessage ?? 'GPS tidak dapat diaktifkan.'),
            backgroundColor: Colors.red.shade700,
          ),
        );
        return;
      }

      await FirebaseFirestore.instance
          .collection('deliveries')
          .doc(delivery.id)
          .update({
        'status': DeliveryStatus.onTheWay,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Status diubah ke "Dalam Perjalanan". Live GPS tracking aktif.',
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal memulai perjalanan: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isUpdating = false);
      }
    }
  }

  Future<void> _markArrived(DeliveryModel delivery) async {
    setState(() => _isUpdating = true);

    try {
      await GpsTrackingService.instance.stopStreamForArrival(
        driver: widget.user,
        delivery: delivery,
      );

      await FirebaseFirestore.instance
          .collection('deliveries')
          .doc(delivery.id)
          .update({
        'status': DeliveryStatus.arrived,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Status diubah ke "Tiba di Lokasi". Stream GPS dihentikan otomatis.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal memperbarui status tiba: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isUpdating = false);
      }
    }
  }

  Future<void> _openPodScreen(DeliveryModel delivery) async {
    final completed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PodScreen(
          driver: widget.user,
          delivery: delivery,
        ),
      ),
    );

    if (completed == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pengiriman selesai dan e-POD tersimpan!'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  Future<void> _showSosIssueDialog(DeliveryModel delivery) async {
    const issueTypes = [
      'Macet Parah',
      'Ban Bocor',
      'Akses Proyek Tutup',
      'Material Ditolak',
    ];
    String selectedType = issueTypes.first;
    final noteController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Row(
                children: [
                  Icon(Icons.report_problem_rounded,
                      color: Colors.red.shade700),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Laporkan Kendala (SOS)',
                      style: TextStyle(fontSize: 17),
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Pilih jenis kendala yang terjadi di lapangan:',
                      style: TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: issueTypes.map((type) {
                        final selected = selectedType == type;
                        return ChoiceChip(
                          label: Text(type),
                          selected: selected,
                          selectedColor: Colors.red.shade100,
                          onSelected: (_) {
                            setDialogState(() {
                              selectedType = type;
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: noteController,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Catatan Tambahan',
                        hintText: 'Jelaskan situasi di lokasi secara singkat...',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Batal'),
                ),
                ElevatedButton.icon(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red.shade700,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.send_rounded, size: 18),
                  label: const Text('Kirim Peringatan'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != true) {
      noteController.dispose();
      return;
    }

    final note = noteController.text.trim().isEmpty
        ? 'Driver melaporkan kendala $selectedType.'
        : noteController.text.trim();
    noteController.dispose();

    setState(() => _isUpdating = true);
    try {
      final firestore = FirebaseFirestore.instance;
      final pos =
          GpsTrackingService.instance.lastPosition.value ?? _previewPosition;

      await firestore.collection('issue_reports').add({
        'deliveryId': delivery.id,
        'deliveryCode': delivery.deliveryCode,
        'driverUid': widget.user.uid,
        'driverName': widget.user.name,
        'plateNumber': widget.user.plateNumber,
        'projectName': delivery.projectName,
        'issueType': selectedType,
        'note': note,
        'latitude': pos?.latitude,
        'longitude': pos?.longitude,
        'resolved': false,
        'createdAt': FieldValue.serverTimestamp(),
      });

      await firestore.collection('deliveries').doc(delivery.id).update({
        'hasIssue': true,
        'latestIssueType': selectedType,
        'latestIssueNote': note,
        'latestIssueAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      await GpsTrackingService.instance.reportIssueLocation(
        driver: widget.user,
        delivery: delivery,
        issueType: selectedType,
        issueNote: note,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Kendala "$selectedType" terkirim ke dashboard Admin!',
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengirim laporan kendala: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isUpdating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final docStream = FirebaseFirestore.instance
        .collection('deliveries')
        .doc(widget.deliveryId)
        .snapshots();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Detail Surat Jalan'),
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: docStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text('Error memuat surat jalan: ${snapshot.error}'),
            );
          }
          if (!snapshot.hasData || !snapshot.data!.exists) {
            return const Center(child: CircularProgressIndicator());
          }

          final delivery = DeliveryModel.fromFirestore(snapshot.data!);
          final currentStepIndex =
              DeliveryStatus.allSteps.indexOf(delivery.status);

          final Position? activePos =
              GpsTrackingService.instance.lastPosition.value ?? _previewPosition;

          if (delivery.hasDestination) {
            final dest =
                LatLng(delivery.destinationLat!, delivery.destinationLng!);
            _lastRouteDest = dest;
            if (activePos != null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  _refreshRouteIfNeeded(
                    LatLng(activePos.latitude, activePos.longitude),
                    dest,
                  );
                }
              });
            }
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Banner Kendala Aktif
                if (delivery.hasIssue)
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.red.shade300),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.warning_amber_rounded,
                            color: Colors.red.shade700),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Kendala Dilaporkan: ${delivery.latestIssueType ?? "-"}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Colors.red.shade900,
                                ),
                              ),
                              if ((delivery.latestIssueNote ?? '').isNotEmpty)
                                Text(
                                  delivery.latestIssueNote!,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Colors.red.shade800,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                // Kartu Status Bertahap
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              delivery.deliveryCode,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: Color(0xFF1E3A5F),
                              ),
                            ),
                            Text(
                              DateFormat('dd MMM yyyy', 'id_ID')
                                  .format(delivery.createdAt),
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Column(
                          children: List.generate(
                            DeliveryStatus.allSteps.length,
                            (idx) {
                              final stepName = DeliveryStatus.allSteps[idx];
                              final isDone = idx < currentStepIndex ||
                                  delivery.status == DeliveryStatus.completed;
                              final isCurrent = idx == currentStepIndex &&
                                  delivery.status != DeliveryStatus.completed;

                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: [
                                    Icon(
                                      isDone
                                          ? Icons.check_circle_rounded
                                          : (isCurrent
                                              ? Icons.radio_button_checked
                                              : Icons.radio_button_unchecked),
                                      size: 20,
                                      color: isDone
                                          ? Colors.green.shade700
                                          : (isCurrent
                                              ? const Color(0xFFF59E0B)
                                              : Colors.grey.shade400),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        stepName,
                                        style: TextStyle(
                                          fontWeight: isCurrent || isDone
                                              ? FontWeight.bold
                                              : FontWeight.normal,
                                          color: isCurrent
                                              ? const Color(0xFF1E3A5F)
                                              : (isDone
                                                  ? Colors.green.shade800
                                                  : Colors.grey.shade600),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Kartu Peta Rute Tujuan & Estimasi Jarak/Waktu (OSRM)
                if (delivery.hasDestination)
                  ValueListenableBuilder<Position?>(
                    valueListenable: GpsTrackingService.instance.lastPosition,
                    builder: (context, livePos, _) {
                      final currentPos = livePos ?? _previewPosition;
                      final destPoint = LatLng(
                        delivery.destinationLat!,
                        delivery.destinationLng!,
                      );
                      final LatLng? driverPoint = currentPos != null
                          ? LatLng(currentPos.latitude, currentPos.longitude)
                          : null;

                      final route = _routeResult;

                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.route_rounded,
                                      color: Color(0xFF1E3A5F), size: 20),
                                  const SizedBox(width: 8),
                                  const Expanded(
                                    child: Text(
                                      'Rute Pengiriman & Estimasi Tiba',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14.5,
                                        color: Color(0xFF1E3A5F),
                                      ),
                                    ),
                                  ),
                                  if (driverPoint != null)
                                    IconButton(
                                      tooltip: 'Pusatkan ke posisi saya',
                                      icon: const Icon(Icons.my_location_rounded,
                                          size: 20),
                                      onPressed: () {
                                        _routeMapController.move(
                                            driverPoint, 14.0);
                                      },
                                    ),
                                ],
                              ),
                              if (route != null) ...[
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    _EtaBadge(
                                      icon: Icons.straighten_rounded,
                                      label:
                                          'Sisa Jarak: ${route.distanceKm.toStringAsFixed(1)} km',
                                      color: Colors.blue.shade800,
                                    ),
                                    _EtaBadge(
                                      icon: Icons.schedule_rounded,
                                      label:
                                          'Estimasi Tiba: ${route.durationMinutes} menit',
                                      color: const Color(0xFF0F766E),
                                    ),
                                    if (route.isFallback)
                                      _EtaBadge(
                                        icon: Icons.signal_wifi_off_rounded,
                                        label: 'Garis Lurus (Offline)',
                                        color: Colors.orange.shade800,
                                      ),
                                  ],
                                ),
                              ] else
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    driverPoint == null
                                        ? 'Menunggu sinyal GPS untuk menghitung jarak & rute...'
                                        : 'Menghitung rute perjalanan...',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 10),
                              SizedBox(
                                height: 220,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: FlutterMap(
                                    mapController: _routeMapController,
                                    options: MapOptions(
                                      initialCenter: driverPoint ?? destPoint,
                                      initialZoom: 13.0,
                                    ),
                                    children: [
                                      TileLayer(
                                        urlTemplate:
                                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                        userAgentPackageName:
                                            'com.arista.material_tracker',
                                      ),
                                      if (route != null)
                                        PolylineLayer(
                                          polylines: [
                                            Polyline(
                                              points: route.points,
                                              color: Colors.blue.shade700,
                                              strokeWidth: 4.5,
                                              pattern: route.isFallback
                                                  ? StrokePattern.dashed(
                                                      segments: const [
                                                        12.0,
                                                        8.0
                                                      ],
                                                    )
                                                  : const StrokePattern.solid(),
                                            ),
                                          ],
                                        ),
                                      MarkerLayer(
                                        markers: [
                                          Marker(
                                            point: destPoint,
                                            width: 44,
                                            height: 44,
                                            alignment: Alignment.topCenter,
                                            child: Icon(
                                              Icons.flag_circle_rounded,
                                              color: Colors.red.shade700,
                                              size: 38,
                                            ),
                                          ),
                                          if (driverPoint != null)
                                            Marker(
                                              point: driverPoint,
                                              width: 42,
                                              height: 42,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.all(6),
                                                decoration: BoxDecoration(
                                                  color: Colors.green.shade700,
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: Colors.white,
                                                    width: 2.5,
                                                  ),
                                                ),
                                                child: const Icon(
                                                  Icons.local_shipping_rounded,
                                                  color: Colors.white,
                                                  size: 20,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                if (delivery.hasDestination) const SizedBox(height: 12),

                // Kartu Status Live GPS Tracking
                ValueListenableBuilder<bool>(
                  valueListenable: GpsTrackingService.instance.isTracking,
                  builder: (context, isTracking, _) {
                    return ValueListenableBuilder<Position?>(
                      valueListenable: GpsTrackingService.instance.lastPosition,
                      builder: (context, pos, _) {
                        final isOnTheWay =
                            delivery.status == DeliveryStatus.onTheWay;
                        return Card(
                          color:
                              isTracking ? Colors.green.shade50 : Colors.white,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      isTracking
                                          ? Icons.gps_fixed_rounded
                                          : Icons.gps_not_fixed_rounded,
                                      color: isTracking
                                          ? Colors.green.shade700
                                          : Colors.grey.shade700,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        isTracking
                                            ? 'Foreground GPS Aktif (Layar Terkunci Tetap Jalan)'
                                            : (isOnTheWay
                                                ? 'Status Dalam Perjalanan (Stream GPS Belum Aktif)'
                                                : 'Live GPS Tracking Nonaktif'),
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: isTracking
                                              ? Colors.green.shade900
                                              : const Color(0xFF1E3A5F),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  pos != null
                                      ? 'Koordinat: ${pos.latitude.toStringAsFixed(6)}, ${pos.longitude.toStringAsFixed(6)}'
                                      : 'Stream GPS otomatis aktif saat status "Dalam Perjalanan" dan berhenti saat "Tiba di Lokasi" / "Selesai".',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Colors.grey.shade700,
                                  ),
                                ),
                                if (isOnTheWay && !isTracking) ...[
                                  const SizedBox(height: 10),
                                  OutlinedButton.icon(
                                    onPressed: _isUpdating
                                        ? null
                                        : () => _startOnTheWay(delivery),
                                    icon: const Icon(Icons.play_arrow_rounded),
                                    label: const Text(
                                      'Aktifkan Ulang Stream GPS',
                                    ),
                                  ),
                                ],
                                if (_lastPermissionError != null) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    _lastPermissionError!.errorMessage ?? '',
                                    style: TextStyle(
                                      color: Colors.red.shade800,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 8,
                                    children: [
                                      if (_lastPermissionError!
                                          .isServiceDisabled)
                                        OutlinedButton(
                                          onPressed: () =>
                                              Geolocator.openLocationSettings(),
                                          child: const Text('Pengaturan GPS'),
                                        ),
                                      if (_lastPermissionError!.isDeniedForever)
                                        OutlinedButton(
                                          onPressed: () => ph.openAppSettings(),
                                          child:
                                              const Text('Pengaturan Aplikasi'),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
                const SizedBox(height: 12),

                // Informasi Proyek, Material, & Penerima
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          delivery.projectName,
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E3A5F),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          delivery.projectAddress,
                          style: TextStyle(color: Colors.grey.shade700),
                        ),
                        if (delivery.notes.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade50,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'Catatan: ${delivery.notes}',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ),
                        ],
                        const Divider(height: 22),
                        const Text(
                          'Daftar Material',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E3A5F),
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...delivery.materials.map(
                          (item) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                const Icon(Icons.inventory_2_outlined,
                                    size: 16, color: Color(0xFFF59E0B)),
                                const SizedBox(width: 8),
                                Expanded(child: Text(item.name)),
                                Text(
                                  item.quantity,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Divider(height: 22),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Kontak Penerima',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.black54,
                                    ),
                                  ),
                                  Text(
                                    delivery.recipientName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14.5,
                                    ),
                                  ),
                                  if (delivery.recipientPhone.isNotEmpty)
                                    Text(
                                      delivery.recipientPhone,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: Colors.grey.shade700,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (delivery.recipientPhone.isNotEmpty)
                              ElevatedButton.icon(
                                onPressed: () => _openWhatsApp(delivery),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.green.shade700,
                                  foregroundColor: Colors.white,
                                ),
                                icon: const Icon(Icons.chat_rounded, size: 18),
                                label: const Text('WhatsApp'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // Tombol Aksi Status Berikutnya
                if (delivery.status == DeliveryStatus.loading)
                  ElevatedButton.icon(
                    onPressed:
                        _isUpdating ? null : () => _startOnTheWay(delivery),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    icon: const Icon(Icons.local_shipping_rounded),
                    label: Text(
                      _isUpdating
                          ? 'Mengaktifkan GPS...'
                          : 'Berangkat (Dalam Perjalanan)',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  )
                else if (delivery.status == DeliveryStatus.onTheWay)
                  ElevatedButton.icon(
                    onPressed:
                        _isUpdating ? null : () => _markArrived(delivery),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange.shade800,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    icon: const Icon(Icons.pin_drop_rounded),
                    label: Text(
                      _isUpdating
                          ? 'Memperbarui Status...'
                          : 'Tiba di Lokasi Proyek',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  )
                else if (delivery.status == DeliveryStatus.arrived)
                  ElevatedButton.icon(
                    onPressed:
                        _isUpdating ? null : () => _openPodScreen(delivery),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1E3A5F),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    icon: const Icon(Icons.verified_outlined),
                    label: const Text(
                      'Isi e-POD (Foto & Tanda Tangan) & Selesai',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.green.shade300),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.check_circle_rounded,
                            color: Colors.green.shade700),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Pengiriman telah selesai dan e-POD sudah tersimpan '
                            '(Diterima oleh: ${delivery.proofRecipientName ?? delivery.recipientName}).',
                            style: TextStyle(
                              color: Colors.green.shade900,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Tombol Darurat (SOS / Laporan Kendala)
                if (delivery.status != DeliveryStatus.completed) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _isUpdating
                        ? null
                        : () => _showSosIssueDialog(delivery),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red.shade700,
                      side: BorderSide(color: Colors.red.shade400, width: 1.5),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Icons.sos_rounded),
                    label: const Text(
                      'Laporkan Kendala Darurat (SOS)',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _EtaBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _EtaBadge({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
