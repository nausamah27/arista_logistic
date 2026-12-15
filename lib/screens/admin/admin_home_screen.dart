import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../models/app_models.dart';
import 'admin_map_screen.dart';
import 'create_delivery_screen.dart';
import 'delivery_history_screen.dart';

class AdminHomeScreen extends StatefulWidget {
  final AppUser user;

  const AdminHomeScreen({
    super.key,
    required this.user,
  });

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  int _selectedIndex = 0;

  Future<void> _handleLogout() async {
    await FirebaseAuth.instance.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final unresolvedIssuesStream = FirebaseFirestore.instance
        .collection('issue_reports')
        .where('resolved', isEqualTo: false)
        .snapshots();

    final pages = [
      const AdminMapScreen(),
      const DeliveryHistoryScreen(),
      CreateDeliveryScreen(
        adminUser: widget.user,
        onCreated: () {
          setState(() {
            _selectedIndex = 1;
          });
        },
      ),
    ];

    const titles = [
      'Live Map Armada',
      'Surat Jalan & e-POD',
      'Buat Surat Jalan Baru',
    ];

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              titles[_selectedIndex],
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            Text(
              'Admin: ${widget.user.name}',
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
      body: IndexedStack(
        index: _selectedIndex,
        children: pages,
      ),
      bottomNavigationBar: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: unresolvedIssuesStream,
        builder: (context, snapshot) {
          final issueCount = snapshot.data?.docs.length ?? 0;

          return NavigationBar(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (index) {
              setState(() {
                _selectedIndex = index;
              });
            },
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.map_outlined),
                selectedIcon: Icon(Icons.map_rounded),
                label: 'Live Map',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: issueCount > 0,
                  label: Text('$issueCount'),
                  child: const Icon(Icons.assignment_outlined),
                ),
                selectedIcon: Badge(
                  isLabelVisible: issueCount > 0,
                  label: Text('$issueCount'),
                  child: const Icon(Icons.assignment_rounded),
                ),
                label: 'Arsip & e-POD',
              ),
              const NavigationDestination(
                icon: Icon(Icons.add_box_outlined),
                selectedIcon: Icon(Icons.add_box_rounded),
                label: 'Surat Jalan',
              ),
            ],
          );
        },
      ),
    );
  }
}
