import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../models/app_models.dart';
import '../admin/admin_map_screen.dart';

class ExecutiveDashboard extends StatelessWidget {
  final AppUser user;

  const ExecutiveDashboard({
    super.key,
    required this.user,
  });

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  Future<void> _handleLogout() async {
    await FirebaseAuth.instance.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final deliveriesStream = FirebaseFirestore.instance
        .collection('deliveries')
        .orderBy('createdAt', descending: true)
        .snapshots();

    final activeDriversStream = FirebaseFirestore.instance
        .collection('active_drivers')
        .where('status', whereIn: [
          DeliveryStatus.onTheWay,
          DeliveryStatus.arrived,
          'Kendala',
        ])
        .snapshots();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Dashboard Petinggi Perusahaan',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold),
            ),
            Text(
              '${user.name} • Mode Pantau Read-Only',
              style: TextStyle(
                fontSize: 11.5,
                color: Colors.white.withOpacity(0.85),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Keluar',
            onPressed: _handleLogout,
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          // Ringkasan KPI Hari Ini
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: deliveriesStream,
            builder: (context, deliverySnap) {
              final deliveries = (deliverySnap.data?.docs ?? [])
                  .map(DeliveryModel.fromFirestore)
                  .toList();
              final now = DateTime.now();

              final totalToday = deliveries
                  .where((d) => _isSameDay(d.createdAt, now))
                  .length;
              final completedToday = deliveries
                  .where((d) =>
                      d.status == DeliveryStatus.completed &&
                      d.completedAt != null &&
                      _isSameDay(d.completedAt!, now))
                  .length;
              final activeIssuesCount =
                  deliveries.where((d) => d.hasIssue).length;

              return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: activeDriversStream,
                builder: (context, activeSnap) {
                  final activeArmadaCount = activeSnap.data?.docs.length ?? 0;

                  return Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _KpiCard(
                                title: 'Pengiriman Hari Ini',
                                value: '$totalToday',
                                icon: Icons.assignment_rounded,
                                color: const Color(0xFF1E3A5F),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _KpiCard(
                                title: 'Armada Aktif',
                                value: '$activeArmadaCount',
                                icon: Icons.local_shipping_rounded,
                                color: Colors.green.shade700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _KpiCard(
                                title: 'Selesai Hari Ini',
                                value: '$completedToday',
                                icon: Icons.verified_rounded,
                                color: Colors.teal.shade700,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _KpiCard(
                                title: 'Kendala Aktif',
                                value: '$activeIssuesCount',
                                icon: Icons.warning_amber_rounded,
                                color: Colors.red.shade700,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),

          // Peta Pantau Read-Only Real-Time
          const Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(18)),
                child: AdminMapScreen(readOnlyMode: true),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _KpiCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Colors.grey.shade700,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
