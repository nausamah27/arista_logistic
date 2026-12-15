import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../models/app_models.dart';

class LoginScreen extends StatefulWidget {
  final String? firebaseInitError;

  const LoginScreen({
    super.key,
    this.firebaseInitError,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _signInWithEmail() async {
    if (widget.firebaseInitError != null) {
      setState(() {
        _errorMessage =
            'Firebase belum terkonfigurasi. Isi FirebaseOptions di lib/main.dart terlebih dahulu.';
      });
      return;
    }

    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _mapAuthError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Terjadi kesalahan saat login: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loginOrCreateDemoAccount({
    required String email,
    required String password,
    required String name,
    required String role,
    String plateNumber = '',
    String vehicleType = '',
  }) async {
    if (widget.firebaseInitError != null) {
      setState(() {
        _errorMessage =
            'Firebase belum terkonfigurasi. Isi FirebaseOptions di lib/main.dart terlebih dahulu.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      UserCredential credential;
      bool newlyCreated = false;

      try {
        credential = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
        newlyCreated = true;
      } on FirebaseAuthException catch (e) {
        if (e.code == 'email-already-in-use') {
          credential = await FirebaseAuth.instance.signInWithEmailAndPassword(
            email: email,
            password: password,
          );
        } else {
          rethrow;
        }
      }

      final uid = credential.user?.uid;
      if (uid != null) {
        final firestore = FirebaseFirestore.instance;
        await firestore.collection('users').doc(uid).set({
          'uid': uid,
          'name': name,
          'email': email,
          'role': role,
          'plateNumber': plateNumber,
          'vehicleType': vehicleType,
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        // Jika baru membuat akun demo Driver, buat 1 Surat Jalan contoh agar langsung siap diuji
        if (newlyCreated && role == UserRoleType.driver) {
          final existingDeliveries = await firestore
              .collection('deliveries')
              .where('driverUid', isEqualTo: uid)
              .limit(1)
              .get();

          if (existingDeliveries.docs.isEmpty) {
            await firestore.collection('deliveries').add({
              'deliveryCode':
                  'SJ-DEMO-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
              'driverUid': uid,
              'driverName': name,
              'plateNumber': plateNumber,
              'vehicleType': vehicleType,
              'projectName': 'Proyek Pembangunan Jembatan Arista',
              'projectAddress':
                  'Jl. Jenderal Sudirman Kav. 45, Jakarta Selatan',
              'destinationLat': -6.224600,
              'destinationLng': 106.809500,
              'materials': [
                {'name': 'Semen Gresik 50kg', 'quantity': '80 Sak'},
                {'name': 'Besi Beton Ulir 13mm', 'quantity': '50 Batang'},
              ],
              'recipientName': 'Pak Andi (Mandor Proyek)',
              'recipientPhone': '6281234567890',
              'notes': 'Pengiriman tahap awal — hubungi mandor sebelum bongkar.',
              'status': DeliveryStatus.loading,
              'hasIssue': false,
              'createdByUid': uid,
              'createdAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
              'hasProof': false,
            });
          }
        }
      }
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _mapAuthError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Gagal membuat/masuk akun demo: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  String _mapAuthError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return 'Format email tidak valid.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Email atau password salah.';
      case 'user-disabled':
        return 'Akun ini telah dinonaktifkan oleh administrator.';
      case 'weak-password':
        return 'Password terlalu lemah (minimal 6 karakter).';
      case 'operation-not-allowed':
        return 'Metode login Email/Password belum diaktifkan di Firebase Console.';
      default:
        return e.message ?? 'Gagal autentikasi (${e.code}).';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF1E3A5F), Color(0xFF2B547E)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF1E3A5F).withOpacity(0.25),
                          blurRadius: 16,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.15),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.local_shipping_rounded,
                            size: 44,
                            color: Color(0xFFF59E0B),
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Arista Logistic System',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Sistem Operasional Pengiriman Material & Live GPS',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.85),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (widget.firebaseInitError != null) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.red.shade300),
                      ),
                      child: Text(
                        'Firebase belum dikonfigurasi. Lengkapi FirebaseOptions di lib/main.dart.\n'
                        'Detail: ${widget.firebaseInitError}',
                        style: TextStyle(
                          color: Colors.red.shade900,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Masuk Akun Perusahaan',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF1E3A5F),
                              ),
                            ),
                            const SizedBox(height: 14),
                            if (_errorMessage != null) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.red.shade50,
                                  borderRadius: BorderRadius.circular(10),
                                  border:
                                      Border.all(color: Colors.red.shade200),
                                ),
                                child: Text(
                                  _errorMessage!,
                                  style: TextStyle(
                                    color: Colors.red.shade900,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            TextFormField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'Email Perusahaan',
                                hintText: 'nama@arista.com',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                              validator: (value) {
                                if (value == null || value.trim().isEmpty) {
                                  return 'Email wajib diisi';
                                }
                                if (!value.contains('@')) {
                                  return 'Format email tidak valid';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                  ),
                                ),
                              ),
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return 'Password wajib diisi';
                                }
                                if (value.length < 6) {
                                  return 'Password minimal 6 karakter';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 18),
                            ElevatedButton.icon(
                              onPressed: _isLoading ? null : _signInWithEmail,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF1E3A5F),
                                foregroundColor: Colors.white,
                              ),
                              icon: _isLoading
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.login_rounded),
                              label: Text(
                                _isLoading ? 'Memproses...' : 'Masuk',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.bolt_rounded,
                                  color: Color(0xFFF59E0B)),
                              SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Buat / Masuk Akun Demo Cepat',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14.5,
                                    color: Color(0xFF1E3A5F),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Otomatis membuat akun demo di Firebase Auth & Firestore (atau langsung masuk jika sudah ada).',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade600,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _DemoRoleButton(
                            label: 'Buat Akun Demo: Driver (Budi Santoso)',
                            subtitle: 'driver@arista.com • Dump Truck B 9123 XYZ',
                            icon: Icons.local_shipping_outlined,
                            color: const Color(0xFF0F766E),
                            isLoading: _isLoading,
                            onTap: () => _loginOrCreateDemoAccount(
                              email: 'driver@arista.com',
                              password: 'password123',
                              name: 'Budi Santoso',
                              role: UserRoleType.driver,
                              plateNumber: 'B 9123 XYZ',
                              vehicleType: 'Dump Truck',
                            ),
                          ),
                          const SizedBox(height: 8),
                          _DemoRoleButton(
                            label: 'Buat Akun Demo: Admin Logistik',
                            subtitle: 'admin@arista.com • Kelola Surat Jalan & Map',
                            icon: Icons.admin_panel_settings_outlined,
                            color: const Color(0xFF1E3A5F),
                            isLoading: _isLoading,
                            onTap: () => _loginOrCreateDemoAccount(
                              email: 'admin@arista.com',
                              password: 'password123',
                              name: 'Siti Rahma (Admin)',
                              role: UserRoleType.admin,
                            ),
                          ),
                          const SizedBox(height: 8),
                          _DemoRoleButton(
                            label: 'Buat Akun Demo: Petinggi / Executive',
                            subtitle: 'petinggi@arista.com • KPI & Pantau Read-Only',
                            icon: Icons.analytics_outlined,
                            color: const Color(0xFFB45309),
                            isLoading: _isLoading,
                            onTap: () => _loginOrCreateDemoAccount(
                              email: 'petinggi@arista.com',
                              password: 'password123',
                              name: 'Hendra Wijaya (Direktur)',
                              role: UserRoleType.executive,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DemoRoleButton extends StatelessWidget {
  final String label;
  final String subtitle;
  final IconData icon;
  final Color color;
  final bool isLoading;
  final VoidCallback onTap;

  const _DemoRoleButton({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.isLoading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: isLoading ? null : onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        side: BorderSide(color: color.withOpacity(0.45)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        alignment: Alignment.centerLeft,
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.arrow_forward_ios_rounded, size: 14, color: color),
        ],
      ),
    );
  }
}
