import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:signature/signature.dart';
import '../../models/app_models.dart';
import '../../services/gps_tracking_service.dart';

class PodScreen extends StatefulWidget {
  final AppUser driver;
  final DeliveryModel delivery;

  const PodScreen({
    super.key,
    required this.driver,
    required this.delivery,
  });

  @override
  State<PodScreen> createState() => _PodScreenState();
}

class _PodScreenState extends State<PodScreen> {
  final _formKey = GlobalKey<FormState>();
  final _recipientController = TextEditingController();
  final _picker = ImagePicker();

  final SignatureController _signatureController = SignatureController(
    penStrokeWidth: 3.5,
    penColor: Colors.black,
    exportBackgroundColor: Colors.white,
  );

  Uint8List? _photoBytes;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _recipientController.dispose();
    _signatureController.dispose();
    super.dispose();
  }

  Future<void> _takeProofPhoto() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final status = await ph.Permission.camera.request();
      if (status.isDenied || status.isPermanentlyDenied) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Izin kamera dibutuhkan untuk memfoto material di lokasi.',
            ),
            action: status.isPermanentlyDenied
                ? SnackBarAction(
                    label: 'Pengaturan',
                    onPressed: () => ph.openAppSettings(),
                  )
                : null,
          ),
        );
        return;
      }
    }

    try {
      final XFile? file = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 40,
        maxWidth: 800,
      );

      if (file == null) return;
      final bytes = await file.readAsBytes();

      if (!mounted) return;
      setState(() {
        _photoBytes = bytes;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengambil foto kamera: $e')),
      );
    }
  }

  Future<void> _submitPodAndComplete() async {
    if (!_formKey.currentState!.validate()) return;

    if (_photoBytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ambil foto material di lokasi terlebih dahulu.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_signatureController.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tanda tangan digital penerima wajib diisi.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final Uint8List? signatureBytes = await _signatureController.toPngBytes();
      if (signatureBytes == null) {
        throw Exception('Gagal mengonversi tanda tangan ke gambar PNG.');
      }

      final photoBase64 = base64Encode(_photoBytes!);
      final signatureBase64 = base64Encode(signatureBytes);
      final recipientName = _recipientController.text.trim();

      final firestore = FirebaseFirestore.instance;

      // Simpan bukti serah terima (Base64 terkompresi) ke koleksi terpisah `delivery_proofs`
      await firestore.collection('delivery_proofs').doc(widget.delivery.id).set({
        'deliveryId': widget.delivery.id,
        'deliveryCode': widget.delivery.deliveryCode,
        'driverUid': widget.driver.uid,
        'driverName': widget.driver.name,
        'plateNumber': widget.driver.plateNumber,
        'projectName': widget.delivery.projectName,
        'recipientName': recipientName,
        'photoBase64': photoBase64,
        'signatureBase64': signatureBase64,
        'submittedAt': FieldValue.serverTimestamp(),
      });

      // Perbarui status surat jalan menjadi Selesai
      await firestore.collection('deliveries').doc(widget.delivery.id).update({
        'status': DeliveryStatus.completed,
        'hasProof': true,
        'proofRecipientName': recipientName,
        'completedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      // Pastikan stream GPS berhenti dan status di active_drivers menjadi offline
      await GpsTrackingService.instance
          .stopTrackingAndSetOffline(widget.driver.uid);

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menyimpan e-POD: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bukti Serah Terima (e-POD)'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Info Ringkas Surat Jalan
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${widget.delivery.deliveryCode} • ${widget.delivery.projectName}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1E3A5F),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.delivery.materialsSummary,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.grey.shade700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Bagian 1: Foto Material di Lokasi
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        '1. Foto Material di Lokasi Proyek',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: Color(0xFF1E3A5F),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (_photoBytes != null) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.memory(
                            _photoBytes!,
                            height: 210,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Ukuran terkompresi: ${(_photoBytes!.lengthInBytes / 1024).toStringAsFixed(1)} KB',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.green.shade700,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ] else
                        Container(
                          height: 150,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.camera_alt_outlined,
                                  size: 40, color: Colors.grey.shade500),
                              const SizedBox(height: 8),
                              Text(
                                'Belum ada foto bukti pengiriman',
                                style: TextStyle(color: Colors.grey.shade600),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _isSubmitting ? null : _takeProofPhoto,
                        icon: const Icon(Icons.photo_camera_rounded),
                        label: Text(
                          _photoBytes == null
                              ? 'Ambil Foto dengan Kamera'
                              : 'Ulangi Foto Kamera',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Bagian 2: Nama Penerima & Tanda Tangan Digital
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        '2. Nama & Tanda Tangan Penerima',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: Color(0xFF1E3A5F),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _recipientController,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: 'Nama Penerima di Lokasi',
                          hintText: 'Contoh: ${widget.delivery.recipientName}',
                          prefixIcon: const Icon(Icons.person_outline),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Nama penerima wajib diisi';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Tanda Tangan Digital:',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _isSubmitting
                                ? null
                                : () => _signatureController.clear(),
                            icon: const Icon(Icons.clear, size: 16),
                            label: const Text('Hapus'),
                          ),
                        ],
                      ),
                      Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade400),
                          borderRadius: BorderRadius.circular(12),
                          color: Colors.white,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Signature(
                            controller: _signatureController,
                            height: 200,
                            backgroundColor: Colors.grey.shade50,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              ElevatedButton.icon(
                onPressed: _isSubmitting ? null : _submitPodAndComplete,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green.shade700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_circle_rounded),
                label: Text(
                  _isSubmitting
                      ? 'Menyimpan e-POD...'
                      : 'Simpan e-POD & Selesaikan Pengiriman',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
