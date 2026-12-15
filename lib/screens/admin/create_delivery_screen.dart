import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/app_models.dart';

class _MaterialFieldControllers {
  final TextEditingController nameController = TextEditingController();
  final TextEditingController quantityController = TextEditingController();

  void dispose() {
    nameController.dispose();
    quantityController.dispose();
  }
}

class CreateDeliveryScreen extends StatefulWidget {
  final AppUser adminUser;
  final VoidCallback? onCreated;

  const CreateDeliveryScreen({
    super.key,
    required this.adminUser,
    this.onCreated,
  });

  @override
  State<CreateDeliveryScreen> createState() => _CreateDeliveryScreenState();
}

class _CreateDeliveryScreenState extends State<CreateDeliveryScreen> {
  final _formKey = GlobalKey<FormState>();
  final _projectNameController = TextEditingController();
  final _projectAddressController = TextEditingController();
  final _recipientNameController = TextEditingController();
  final _recipientPhoneController = TextEditingController();
  final _notesController = TextEditingController();

  final List<_MaterialFieldControllers> _materialRows = [
    _MaterialFieldControllers(),
  ];

  String? _selectedDriverUid;
  bool _isSaving = false;

  @override
  void dispose() {
    _projectNameController.dispose();
    _projectAddressController.dispose();
    _recipientNameController.dispose();
    _recipientPhoneController.dispose();
    _notesController.dispose();
    for (final row in _materialRows) {
      row.dispose();
    }
    super.dispose();
  }

  void _addMaterialRow() {
    setState(() {
      _materialRows.add(_MaterialFieldControllers());
    });
  }

  void _removeMaterialRow(int index) {
    if (_materialRows.length <= 1) return;
    setState(() {
      final removed = _materialRows.removeAt(index);
      removed.dispose();
    });
  }

  Future<void> _submitDelivery(List<AppUser> drivers) async {
    if (!_formKey.currentState!.validate()) return;

    final selectedDriver = drivers.firstWhere(
      (d) => d.uid == _selectedDriverUid,
      orElse: () => const AppUser(uid: '', name: '', email: '', role: 'driver'),
    );

    if (selectedDriver.uid.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih driver terlebih dahulu.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final materials = _materialRows
        .map(
          (row) => {
            'name': row.nameController.text.trim(),
            'quantity': row.quantityController.text.trim(),
          },
        )
        .toList();

    setState(() => _isSaving = true);

    try {
      final now = DateTime.now();
      final code =
          'SJ-${DateFormat('yyyyMMdd-HHmmss').format(now)}';

      await FirebaseFirestore.instance.collection('deliveries').add({
        'deliveryCode': code,
        'driverUid': selectedDriver.uid,
        'driverName': selectedDriver.name,
        'plateNumber': selectedDriver.plateNumber,
        'vehicleType': selectedDriver.vehicleType,
        'projectName': _projectNameController.text.trim(),
        'projectAddress': _projectAddressController.text.trim(),
        'materials': materials,
        'recipientName': _recipientNameController.text.trim(),
        'recipientPhone': _recipientPhoneController.text.trim(),
        'notes': _notesController.text.trim(),
        'status': DeliveryStatus.loading,
        'hasIssue': false,
        'createdByUid': widget.adminUser.uid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'hasProof': false,
      });

      if (!mounted) return;
      _projectNameController.clear();
      _projectAddressController.clear();
      _recipientNameController.clear();
      _recipientPhoneController.clear();
      _notesController.clear();
      setState(() {
        _selectedDriverUid = null;
        for (final row in _materialRows) {
          row.dispose();
        }
        _materialRows
          ..clear()
          ..add(_MaterialFieldControllers());
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Surat jalan $code berhasil dibuat & dikirim ke Driver!'),
          backgroundColor: Colors.green.shade700,
        ),
      );
      widget.onCreated?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal membuat surat jalan: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final driversStream = FirebaseFirestore.instance
        .collection('users')
        .where('role', isEqualTo: UserRoleType.driver)
        .snapshots();

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: driversStream,
      builder: (context, snapshot) {
        final drivers = (snapshot.data?.docs ?? [])
            .map(AppUser.fromFirestore)
            .toList()
          ..sort((a, b) => a.name.compareTo(b.name));

        if (_selectedDriverUid != null &&
            !drivers.any((d) => d.uid == _selectedDriverUid)) {
          _selectedDriverUid = null;
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '1. Pilih Driver & Armada',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E3A5F),
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (snapshot.connectionState == ConnectionState.waiting)
                          const LinearProgressIndicator()
                        else if (drivers.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade50,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.amber.shade300),
                            ),
                            child: const Text(
                              'Belum ada akun Driver terdaftar di koleksi "users". '
                              'Gunakan tombol "Buat Akun Demo: Driver" di layar login terlebih dahulu.',
                              style: TextStyle(fontSize: 12.5),
                            ),
                          )
                        else
                          DropdownButtonFormField<String>(
                            value: _selectedDriverUid,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Driver Bertugas',
                              prefixIcon: Icon(Icons.local_shipping_outlined),
                            ),
                            items: drivers.map((driver) {
                              final info = [
                                driver.name,
                                if (driver.plateNumber.isNotEmpty)
                                  driver.plateNumber,
                                if (driver.vehicleType.isNotEmpty)
                                  driver.vehicleType,
                              ].join(' • ');
                              return DropdownMenuItem<String>(
                                value: driver.uid,
                                child: Text(
                                  info,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }).toList(),
                            onChanged: (value) {
                              setState(() {
                                _selectedDriverUid = value;
                              });
                            },
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Pilih driver terlebih dahulu';
                              }
                              return null;
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '2. Tujuan Proyek & Penerima',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E3A5F),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _projectNameController,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Nama Proyek',
                            hintText: 'Contoh: Proyek Gedung Arista Tower',
                            prefixIcon: Icon(Icons.apartment_rounded),
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Nama proyek wajib diisi'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _projectAddressController,
                          maxLines: 2,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Alamat Lengkap Proyek',
                            hintText: 'Jl. Gatot Subroto No. 12, Jakarta',
                            prefixIcon: Icon(Icons.location_on_outlined),
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Alamat proyek wajib diisi'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _recipientNameController,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Nama Penerima di Lokasi',
                            hintText: 'Contoh: Pak Andi (Mandor)',
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Nama penerima wajib diisi'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _recipientPhoneController,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Nomor HP / WhatsApp Penerima',
                            hintText: 'Contoh: 081234567890',
                            prefixIcon: Icon(Icons.phone_outlined),
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Nomor HP penerima wajib diisi'
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              '3. Daftar Material',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF1E3A5F),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _addMaterialRow,
                              icon: const Icon(Icons.add_circle_outline,
                                  size: 18),
                              label: const Text('Tambah Baris'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ...List.generate(_materialRows.length, (index) {
                          final row = _materialRows[index];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: TextFormField(
                                    controller: row.nameController,
                                    decoration: InputDecoration(
                                      labelText: 'Material ${index + 1}',
                                      hintText: 'Semen / Besi / Pasir',
                                    ),
                                    validator: (v) =>
                                        (v == null || v.trim().isEmpty)
                                            ? 'Wajib diisi'
                                            : null,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 2,
                                  child: TextFormField(
                                    controller: row.quantityController,
                                    decoration: const InputDecoration(
                                      labelText: 'Jumlah',
                                      hintText: '50 Sak',
                                    ),
                                    validator: (v) =>
                                        (v == null || v.trim().isEmpty)
                                            ? 'Wajib'
                                            : null,
                                  ),
                                ),
                                if (_materialRows.length > 1)
                                  IconButton(
                                    onPressed: () => _removeMaterialRow(index),
                                    icon: Icon(
                                      Icons.delete_outline,
                                      color: Colors.red.shade600,
                                    ),
                                  ),
                              ],
                            ),
                          );
                        }),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _notesController,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Catatan Pengiriman (Opsional)',
                            hintText: 'Instruksi khusus bongkar muat...',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                ElevatedButton.icon(
                  onPressed: _isSaving || drivers.isEmpty
                      ? null
                      : () => _submitDelivery(drivers),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E3A5F),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  icon: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.send_rounded),
                  label: Text(
                    _isSaving
                        ? 'Menyimpan Surat Jalan...'
                        : 'Terbitkan Surat Jalan ke Driver',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
