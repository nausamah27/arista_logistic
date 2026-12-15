import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'models/app_models.dart';
import 'screens/admin/admin_home_screen.dart';
import 'screens/driver/driver_home_screen.dart';
import 'screens/executive/executive_dashboard.dart';
import 'screens/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('id_ID', null);

  String? firebaseInitError;

  try {
    // Inisialisasi Firebase secara manual agar kompatibel dengan FlutLab.io
    // tanpa perlu menjalankan CLI `flutterfire configure`.
    // Ganti nilai placeholder di bawah ini dengan konfigurasi dari Firebase Console
    // (Project Settings -> Your apps -> Web / Android app config).
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: "AIzaSyAcpwFHjn4KlOZuAZOxjTp9NibGsFnd790",
        authDomain: "logistik-proyek-app.firebaseapp.com",
        projectId: "logistik-proyek-app",
        storageBucket: "logistik-proyek-app.firebasestorage.app",
        messagingSenderId: "351311388849",
        appId: "1:351311388849:web:abbd8adc662d288b2b0290",
      ),
    );
  } catch (e) {
    firebaseInitError = e.toString();
  }

  runApp(MaterialTrackerApp(firebaseInitError: firebaseInitError));
}

class MaterialTrackerApp extends StatelessWidget {
  final String? firebaseInitError;

  const MaterialTrackerApp({
    super.key,
    this.firebaseInitError,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Arista Material Logistic',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1E3A5F),
          secondary: const Color(0xFFF59E0B),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF4F6F9),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1E3A5F),
          foregroundColor: Colors.white,
          centerTitle: false,
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          elevation: 1.5,
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.grey.shade50,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF1E3A5F), width: 2),
          ),
        ),
      ),
      home: firebaseInitError != null
          ? LoginScreen(firebaseInitError: firebaseInitError)
          : const AuthGate(),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, authSnapshot) {
        if (authSnapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final firebaseUser = authSnapshot.data;
        if (firebaseUser == null) {
          return const LoginScreen();
        }

        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('users')
              .doc(firebaseUser.uid)
              .snapshots(),
          builder: (context, userSnapshot) {
            if (userSnapshot.connectionState == ConnectionState.waiting) {
              return const Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('Memuat profil pengguna...'),
                    ],
                  ),
                ),
              );
            }

            if (userSnapshot.hasError) {
              return _ProfileErrorScaffold(
                message: 'Gagal memuat data pengguna: ${userSnapshot.error}',
              );
            }

            final doc = userSnapshot.data;
            if (doc == null || !doc.exists) {
              return const _ProfileErrorScaffold(
                message:
                    'Profil akun tidak ditemukan di koleksi Firestore "users".\n'
                    'Pastikan dokumen user sudah terdaftar atau gunakan tombol Buat Akun Demo di halaman login.',
              );
            }

            final appUser = AppUser.fromFirestore(doc);

            switch (appUser.role) {
              case UserRoleType.admin:
                return AdminHomeScreen(user: appUser);
              case UserRoleType.executive:
                return ExecutiveDashboard(user: appUser);
              case UserRoleType.driver:
              default:
                return DriverHomeScreen(user: appUser);
            }
          },
        );
      },
    );
  }
}

class _ProfileErrorScaffold extends StatelessWidget {
  final String message;

  const _ProfileErrorScaffold({required this.message});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.account_circle_outlined,
                  size: 60, color: Colors.red.shade400),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () async {
                  await FirebaseAuth.instance.signOut();
                },
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Kembali ke Halaman Login'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
