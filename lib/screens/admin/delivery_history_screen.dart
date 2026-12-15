import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/app_models.dart';

class DeliveryHistoryScreen extends StatefulWidget {
  const DeliveryHistoryScreen({super.key});

  @override
  State<DeliveryHistoryScreen> createState() => _DeliveryHistoryScreenState();
}

class _DeliveryHistoryScreenState extends State<DeliveryHistoryScreen> {
  String _selectedFilter = 'Semua';
  bool _isExportingCsv = false;

  static const List<String> _filters = [
    'Semua',
    DeliveryStatus.loading,
    DeliveryStatus.onTheWay,
    DeliveryStatus.arrived,
    DeliveryStatus.completed,
    'Kendala',
  ];

  Color _statusColor(DeliveryModel delivery) {
    if (delivery.hasIssue) return Colors.red.shade700;
    switch (delivery.status) {
      case DeliveryStatus.onTheWay:
        return Colors.green.shade700;
      case DeliveryStatus.arrived:
        return Colors.orange.shade800;
      case DeliveryStatus.completed:
        return Colors.blueGrey.shade700;
      case DeliveryStatus.loading:
      default:
        return const Color(0xFF1E3A5F);
    }
  }

  Future<void> _exportDeliveriesToCsv() async {
    if (_isExportingCsv) return;
    setState(() => _isExportingCsv = true);

    try {
      final snap = await FirebaseFirestore.instance
          .collection('deliveries')
          .orderBy('createdAt', descending: true)
          .get();

      final deliveries =
          snap.docs.map(DeliveryModel.fromFirestore).toList();

      if (deliveries.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Belum ada data pengiriman untuk di-export.'),
          ),
        );
        return;
      }

      final List<List<dynamic>> rows = [
        [
          'Tanggal',
          'Nama Proyek',
          'Alamat',
          'Material',
          'Nama Driver',
          'Plat Nomor',
          'Status',
          'Penerima',
          'Kendala',
        ],
        ...deliveries.map((d) {
          final tanggal = DateFormat('dd/MM/yyyy HH:mm').format(d.createdAt);
          final penerima = (d.proofRecipientName ?? '').isNotEmpty
              ? d.proofRecipientName!
              : d.recipientName;
          final kendala = d.hasIssue
              ? '${d.latestIssueType ?? "Kendala"}${(d.latestIssueNote ?? "").isNotEmpty ? ": ${d.latestIssueNote}" : ""}'
              : 'Tidak Ada';

          return [
            tanggal,
            d.projectName,
            d.projectAddress,
            d.materialsSummary,
            d.driverName,
            d.plateNumber,
            d.status,
            penerima,
            kendala,
          ];
        }),
      ];

      final String csvString = const ListToCsvConverter().convert(rows);
      final Uint8List csvBytes = Uint8List.fromList(utf8.encode(csvString));
      final String dateTag = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
      final String fileName = 'laporan_pengiriman_arista_$dateTag.csv';

      final XFile csvFile = XFile.fromData(
        csvBytes,
        mimeType: 'text/csv',
      );

      await Share.shareXFiles(
        [csvFile],
        text: 'Laporan Pengiriman Material Arista Logistic ($dateTag)',
        subject: 'Laporan Pengiriman Material Arista',
        fileNameOverrides: [fileName],
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal export laporan CSV: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isExportingCsv = false);
      }
    }
  }

  Future<void> _resolveIssue({
    required String issueDocId,
    required String deliveryId,
    required String driverUid,
  }) async {
    try {
      final firestore = FirebaseFirestore.instance;
      await firestore.collection('issue_reports').doc(issueDocId).update({
        'resolved': true,
        'resolvedAt': FieldValue.serverTimestamp(),
      });

      final deliverySnap =
          await firestore.collection('deliveries').doc(deliveryId).get();
      final currentStatus =
          (deliverySnap.data()?['status'] as String?) ?? DeliveryStatus.loading;

      await firestore.collection('deliveries').doc(deliveryId).update({
        'hasIssue': false,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (currentStatus == DeliveryStatus.onTheWay ||
          currentStatus == DeliveryStatus.arrived) {
        await firestore.collection('active_drivers').doc(driverUid).set({
          'hasIssue': false,
          'status': currentStatus,
          'lastUpdated': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } else {
        await firestore.collection('active_drivers').doc(driverUid).set({
          'hasIssue': false,
          'status': 'offline',
          'lastUpdated': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Kendala ditandai sudah teratasi.'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memperbarui kendala: $e')),
      );
    }
  }

  Future<void> _showProofDetailDialog(DeliveryModel delivery) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          insetPadding: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500, maxHeight: 680),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                  decoration: const BoxDecoration(
                    color: Color(0xFF1E3A5F),
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(18)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_rounded, color: Colors.white),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Arsip e-POD • ${delivery.deliveryCode}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 15.5,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        icon: const Icon(Icons.close, color: Colors.white),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          delivery.projectName,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: Color(0xFF1E3A5F),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Driver: ${delivery.driverName} (${delivery.plateNumber})',
                          style: TextStyle(color: Colors.grey.shade700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Material: ${delivery.materialsSummary}',
                          style: const TextStyle(fontSize: 13),
                        ),
                        const Divider(height: 22),
                        if (!delivery.hasProof)
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              'Belum ada bukti e-POD karena status pengiriman masih "${delivery.status}".',
                              style: TextStyle(color: Colors.grey.shade700),
                            ),
                          )
                        else
                          FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                            future: FirebaseFirestore.instance
                                .collection('delivery_proofs')
                                .doc(delivery.id)
                                .get(),
                            builder: (context, proofSnap) {
                              if (proofSnap.connectionState ==
                                  ConnectionState.waiting) {
                                return const Padding(
                                  padding: EdgeInsets.all(24),
                                  child: Center(
                                    child: CircularProgressIndicator(),
                                  ),
                                );
                              }
                              if (!proofSnap.hasData || !proofSnap.data!.exists) {
                                return const Text(
                                  'Dokumen bukti e-POD tidak ditemukan di Firestore.',
                                );
                              }

                              final proof = DeliveryProofModel.fromFirestore(
                                proofSnap.data!,
                              );

                              Uint8List? photoBytes;
                              Uint8List? sigBytes;
                              try {
                                if (proof.photoBase64.isNotEmpty) {
                                  photoBytes = base64Decode(proof.photoBase64);
                                }
                              } catch (_) {}
                              try {
                                if (proof.signatureBase64.isNotEmpty) {
                                  sigBytes =
                                      base64Decode(proof.signatureBase64);
                                }
                              } catch (_) {}

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Diterima Oleh: ${proof.recipientName}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14.5,
                                    ),
                                  ),
                                  if (proof.submittedAt != null)
                                    Text(
                                      'Waktu Serah Terima: ${DateFormat('dd MMM yyyy, HH:mm', 'id_ID').format(proof.submittedAt!)}',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: Colors.grey.shade700,
                                      ),
                                    ),
                                  const SizedBox(height: 14),
                                  const Text(
                                    'Foto Material di Lokasi:',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  if (photoBytes != null)
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: Image.memory(
                                        photoBytes,
                                        height: 200,
                                        fit: BoxFit.cover,
                                      ),
                                    )
                                  else
                                    const Text('Foto tidak tersedia'),
                                  const SizedBox(height: 14),
                                  const Text(
                                    'Tanda Tangan Digital Penerima:',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  if (sigBytes != null)
                                    Container(
                                      height: 140,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        border: Border.all(
                                          color: Colors.grey.shade300,
                                        ),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Image.memory(
                                        sigBytes,
                                        fit: BoxFit.contain,
                                      ),
                                    )
                                  else
                                    const Text('Tanda tangan tidak tersedia'),
                                ],
                              );
                            },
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final unresolvedIssuesStream = FirebaseFirestore.instance
        .collection('issue_reports')
        .where('resolved', isEqualTo: false)
        .snapshots();

    final deliveriesStream = FirebaseFirestore.instance
        .collection('deliveries')
        .orderBy('createdAt', descending: true)
        .snapshots();

    return Column(
      children: [
        // Bar Header + Tombol Export CSV
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Riwayat & Arsip Pengiriman',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: Color(0xFF1E3A5F),
                      ),
                    ),
                    Text(
                      'Unduh atau bagikan rekap seluruh pengiriman (.csv)',
                      style: TextStyle(fontSize: 11.5, color: Colors.black54),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: _isExportingCsv ? null : _exportDeliveriesToCsv,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
                icon: _isExportingCsv
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.download_rounded, size: 18),
                label: Text(
                  _isExportingCsv ? 'Memproses...' : 'Export CSV',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),

        // Banner Peringatan Kendala Aktif
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: unresolvedIssuesStream,
          builder: (context, issueSnapshot) {
            final issueDocs = issueSnapshot.data?.docs ?? [];
            if (issueDocs.isEmpty) return const SizedBox.shrink();

            final sorted = [...issueDocs]..sort((a, b) {
                final tA = a.data()['createdAt'];
                final tB = b.data()['createdAt'];
                if (tA is Timestamp && tB is Timestamp) {
                  return tB.compareTo(tA);
                }
                return 0;
              });
            final latestDoc = sorted.first;
            final latest = latestDoc.data();

            return Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(14, 8, 14, 4),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.red.shade400),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.warning_amber_rounded,
                          color: Colors.red.shade700),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'PERINGATAN KENDALA (${sorted.length} Aktif)',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade900,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _resolveIssue(
                          issueDocId: latestDoc.id,
                          deliveryId:
                              (latest['deliveryId'] as String?) ?? '',
                          driverUid: (latest['driverUid'] as String?) ?? '',
                        ),
                        child: const Text('Tandai Teratasi'),
                      ),
                    ],
                  ),
                  Text(
                    '${latest['driverName'] ?? '-'} (${latest['plateNumber'] ?? '-'}) — '
                    '${latest['issueType'] ?? 'Kendala'} di ${latest['projectName'] ?? '-'}',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Colors.red.shade900,
                      fontSize: 12.5,
                    ),
                  ),
                  if (((latest['note'] as String?) ?? '').isNotEmpty)
                    Text(
                      latest['note'] as String,
                      style: TextStyle(
                        color: Colors.red.shade800,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            );
          },
        ),

        // Filter Status
        SizedBox(
          height: 54,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            itemCount: _filters.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final filter = _filters[index];
              final selected = _selectedFilter == filter;
              return ChoiceChip(
                label: Text(filter),
                selected: selected,
                selectedColor: const Color(0xFF1E3A5F),
                labelStyle: TextStyle(
                  color: selected ? Colors.white : Colors.black87,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
                onSelected: (_) {
                  setState(() => _selectedFilter = filter);
                },
              );
            },
          ),
        ),

        // Daftar Surat Jalan & e-POD
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: deliveriesStream,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Text('Gagal memuat riwayat: ${snapshot.error}'),
                );
              }
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              final all = (snapshot.data?.docs ?? [])
                  .map(DeliveryModel.fromFirestore)
                  .toList();

              final filtered = all.where((d) {
                if (_selectedFilter == 'Semua') return true;
                if (_selectedFilter == 'Kendala') return d.hasIssue;
                return d.status == _selectedFilter;
              }).toList();

              if (filtered.isEmpty) {
                return Center(
                  child: Text(
                    'Tidak ada data pengiriman untuk filter "$_selectedFilter".',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final delivery = filtered[index];
                  final badgeColor = _statusColor(delivery);
                  final dateText = DateFormat('dd MMM yyyy, HH:mm', 'id_ID')
                      .format(delivery.createdAt);

                  return Card(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _showProofDetailDialog(delivery),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  delivery.deliveryCode,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF1E3A5F),
                                  ),
                                ),
                                const Spacer(),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: badgeColor.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    delivery.hasIssue
                                        ? '${delivery.status} • KENDALA'
                                        : delivery.status,
                                    style: TextStyle(
                                      color: badgeColor,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              delivery.projectName,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Driver: ${delivery.driverName} (${delivery.plateNumber})',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Colors.grey.shade700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              delivery.materialsSummary,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  dateText,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Colors.grey.shade600,
                                  ),
                                ),
                                if (delivery.hasProof)
                                  TextButton.icon(
                                    onPressed: () =>
                                        _showProofDetailDialog(delivery),
                                    icon: const Icon(
                                      Icons.photo_library_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Lihat e-POD'),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
