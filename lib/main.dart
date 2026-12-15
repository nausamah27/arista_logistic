import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'screens/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  String? firebaseInitError;

  try {
    // Inisialisasi Firebase secara manual agar ramah untuk FlutLab.io
    // tanpa perlu menjalankan CLI `flutterfire configure`.
    // Ganti nilai placeholder di bawah ini dengan konfigurasi dari Firebase Console
    // (Project Settings -> Your apps -> Web / Android app config).
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'GANTI_DENGAN_API_KEY_FIREBASE_ANDA',
        appId: 'GANTI_DENGAN_APP_ID_FIREBASE_ANDA',
        messagingSenderId: 'GANTI_DENGAN_MESSAGING_SENDER_ID_ANDA',
        projectId: 'GANTI_DENGAN_PROJECT_ID_ANDA',
        storageBucket: 'GANTI_DENGAN_PROJECT_ID_ANDA.appspot.com',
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
      title: 'Arista Material Tracker',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1E3A5F),
          secondary: const Color(0xFFF59E0B),
          brightness: Brightness.light,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1E3A5F),
          foregroundColor: Colors.white,
          centerTitle: true,
          elevation: 0,
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.grey.shade100,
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
      home: LoginScreen(firebaseInitError: firebaseInitError),
    );
  }
}
