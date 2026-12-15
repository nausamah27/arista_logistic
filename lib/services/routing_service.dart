import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class RouteResult {
  final List<LatLng> points;
  final double distanceKm;
  final int durationMinutes;
  final bool isFallback;

  const RouteResult({
    required this.points,
    required this.distanceKm,
    required this.durationMinutes,
    required this.isFallback,
  });
}

class RoutingService {
  static const Distance _distanceCalculator = Distance();

  /// Mengambil rute jalan raya dari OSRM public API.
  /// Jika API gagal / offline / timeout, otomatis mengembalikan garis lurus (isFallback = true)
  /// beserta estimasi jarak Haversine agar aplikasi tidak crash.
  static Future<RouteResult> fetchRoute(LatLng start, LatLng end) async {
    try {
      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${start.longitude},${start.latitude};${end.longitude},${end.latitude}'
        '?overview=full&geometries=geojson',
      );

      final response = await http.get(url).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final routes = decoded['routes'];
          if (routes is List && routes.isNotEmpty) {
            final firstRoute = routes.first as Map<String, dynamic>;
            final distanceMeters =
                (firstRoute['distance'] as num?)?.toDouble() ?? 0.0;
            final durationSeconds =
                (firstRoute['duration'] as num?)?.toDouble() ?? 0.0;

            final geometry = firstRoute['geometry'];
            final List<LatLng> points = [];

            if (geometry is Map<String, dynamic>) {
              final coords = geometry['coordinates'];
              if (coords is List) {
                for (final pair in coords) {
                  if (pair is List && pair.length >= 2) {
                    final lng = (pair[0] as num).toDouble();
                    final lat = (pair[1] as num).toDouble();
                    points.add(LatLng(lat, lng));
                  }
                }
              }
            }

            if (points.isNotEmpty) {
              final km = distanceMeters / 1000.0;
              final minutes = (durationSeconds / 60.0).ceil();
              return RouteResult(
                points: points,
                distanceKm: km,
                durationMinutes: minutes < 1 ? 1 : minutes,
                isFallback: false,
              );
            }
          }
        }
      }
    } catch (_) {
      // Fallback ke garis lurus di bawah jika jaringan offline / timeout / error parsing
    }

    return _buildFallbackRoute(start, end);
  }

  static RouteResult _buildFallbackRoute(LatLng start, LatLng end) {
    final meters = _distanceCalculator.as(LengthUnit.Meter, start, end);
    final km = meters / 1000.0;
    // Estimasi kasar kecepatan rata-rata armada proyek ~35 km/jam
    final estimatedMinutes = ((km / 35.0) * 60.0).ceil();
    return RouteResult(
      points: [start, end],
      distanceKm: km,
      durationMinutes: estimatedMinutes < 1 ? 1 : estimatedMinutes,
      isFallback: true,
    );
  }
}
