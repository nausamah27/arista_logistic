import 'package:cloud_firestore/cloud_firestore.dart';

class DeliveryStatus {
  static const String loading = 'Muat di Gudang';
  static const String onTheWay = 'Dalam Perjalanan';
  static const String arrived = 'Tiba di Lokasi';
  static const String completed = 'Selesai';

  static const List<String> allSteps = [
    loading,
    onTheWay,
    arrived,
    completed,
  ];
}

class UserRoleType {
  static const String driver = 'driver';
  static const String admin = 'admin';
  static const String executive = 'executive';

  static String label(String role) {
    switch (role) {
      case driver:
        return 'Driver Pengiriman';
      case admin:
        return 'Admin Logistik';
      case executive:
        return 'Petinggi Perusahaan';
      default:
        return role;
    }
  }
}

class AppUser {
  final String uid;
  final String name;
  final String email;
  final String role;
  final String plateNumber;
  final String vehicleType;

  const AppUser({
    required this.uid,
    required this.name,
    required this.email,
    required this.role,
    this.plateNumber = '',
    this.vehicleType = '',
  });

  factory AppUser.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? <String, dynamic>{};
    return AppUser(
      uid: (data['uid'] as String?) ?? doc.id,
      name: (data['name'] as String?) ?? 'Pengguna',
      email: (data['email'] as String?) ?? '',
      role: (data['role'] as String?) ?? UserRoleType.driver,
      plateNumber: (data['plateNumber'] as String?) ?? '',
      vehicleType: (data['vehicleType'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'name': name,
      'email': email,
      'role': role,
      'plateNumber': plateNumber,
      'vehicleType': vehicleType,
    };
  }
}

class MaterialItem {
  final String name;
  final String quantity;

  const MaterialItem({
    required this.name,
    required this.quantity,
  });

  factory MaterialItem.fromMap(Map<String, dynamic> map) {
    return MaterialItem(
      name: (map['name'] as String?) ?? '-',
      quantity: (map['quantity'] as String?) ?? '-',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'quantity': quantity,
    };
  }
}

class DeliveryModel {
  final String id;
  final String deliveryCode;
  final String driverUid;
  final String driverName;
  final String plateNumber;
  final String vehicleType;
  final String projectName;
  final String projectAddress;
  final List<MaterialItem> materials;
  final String recipientName;
  final String recipientPhone;
  final String notes;
  final String status;
  final bool hasIssue;
  final String? latestIssueType;
  final String? latestIssueNote;
  final DateTime? latestIssueAt;
  final String createdByUid;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? completedAt;
  final double? destinationLat;
  final double? destinationLng;
  final bool hasProof;
  final String? proofRecipientName;

  const DeliveryModel({
    required this.id,
    required this.deliveryCode,
    required this.driverUid,
    required this.driverName,
    required this.plateNumber,
    required this.vehicleType,
    required this.projectName,
    required this.projectAddress,
    required this.materials,
    required this.recipientName,
    required this.recipientPhone,
    required this.notes,
    required this.status,
    required this.hasIssue,
    this.latestIssueType,
    this.latestIssueNote,
    this.latestIssueAt,
    required this.createdByUid,
    required this.createdAt,
    required this.updatedAt,
    this.completedAt,
    this.destinationLat,
    this.destinationLng,
    required this.hasProof,
    this.proofRecipientName,
  });

  factory DeliveryModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? <String, dynamic>{};
    final rawMaterials = data['materials'];
    final List<MaterialItem> parsedMaterials = [];

    if (rawMaterials is List) {
      for (final item in rawMaterials) {
        if (item is Map<String, dynamic>) {
          parsedMaterials.add(MaterialItem.fromMap(item));
        } else if (item is Map) {
          parsedMaterials.add(
            MaterialItem.fromMap(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    DateTime parseDate(dynamic value) {
      if (value is Timestamp) return value.toDate().toLocal();
      return DateTime.now();
    }

    DateTime? parseNullableDate(dynamic value) {
      if (value is Timestamp) return value.toDate().toLocal();
      return null;
    }

    return DeliveryModel(
      id: doc.id,
      deliveryCode: (data['deliveryCode'] as String?) ?? doc.id,
      driverUid: (data['driverUid'] as String?) ?? '',
      driverName: (data['driverName'] as String?) ?? '-',
      plateNumber: (data['plateNumber'] as String?) ?? '-',
      vehicleType: (data['vehicleType'] as String?) ?? '-',
      projectName: (data['projectName'] as String?) ?? 'Proyek Tanpa Nama',
      projectAddress: (data['projectAddress'] as String?) ?? '-',
      materials: parsedMaterials,
      recipientName: (data['recipientName'] as String?) ?? '-',
      recipientPhone: (data['recipientPhone'] as String?) ?? '',
      notes: (data['notes'] as String?) ?? '',
      status: (data['status'] as String?) ?? DeliveryStatus.loading,
      hasIssue: (data['hasIssue'] as bool?) ?? false,
      latestIssueType: data['latestIssueType'] as String?,
      latestIssueNote: data['latestIssueNote'] as String?,
      latestIssueAt: parseNullableDate(data['latestIssueAt']),
      createdByUid: (data['createdByUid'] as String?) ?? '',
      createdAt: parseDate(data['createdAt']),
      updatedAt: parseDate(data['updatedAt']),
      completedAt: parseNullableDate(data['completedAt']),
      destinationLat: (data['destinationLat'] as num?)?.toDouble(),
      destinationLng: (data['destinationLng'] as num?)?.toDouble(),
      hasProof: (data['hasProof'] as bool?) ?? false,
      proofRecipientName: data['proofRecipientName'] as String?,
    );
  }

  bool get hasDestination => destinationLat != null && destinationLng != null;

  String get materialsSummary {
    if (materials.isEmpty) return 'Tidak ada daftar material';
    return materials.map((m) => '${m.name} (${m.quantity})').join(', ');
  }
}

class ActiveDriverModel {
  final String driverUid;
  final String driverName;
  final String plateNumber;
  final String vehicleType;
  final String deliveryId;
  final String projectName;
  final double latitude;
  final double longitude;
  final double? destinationLat;
  final double? destinationLng;
  final String status;
  final bool hasIssue;
  final String? issueType;
  final String? issueNote;
  final DateTime? lastUpdated;

  const ActiveDriverModel({
    required this.driverUid,
    required this.driverName,
    required this.plateNumber,
    required this.vehicleType,
    required this.deliveryId,
    required this.projectName,
    required this.latitude,
    required this.longitude,
    this.destinationLat,
    this.destinationLng,
    required this.status,
    required this.hasIssue,
    this.issueType,
    this.issueNote,
    this.lastUpdated,
  });

  static ActiveDriverModel? fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    if (data == null) return null;
    final lat = (data['latitude'] as num?)?.toDouble();
    final lng = (data['longitude'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;

    final rawTimestamp = data['lastUpdated'];
    final lastUpdated =
        rawTimestamp is Timestamp ? rawTimestamp.toDate().toLocal() : null;

    return ActiveDriverModel(
      driverUid: (data['driverUid'] as String?) ?? doc.id,
      driverName: (data['driverName'] as String?) ?? 'Driver',
      plateNumber: (data['plateNumber'] as String?) ?? '-',
      vehicleType: (data['vehicleType'] as String?) ?? '-',
      deliveryId: (data['deliveryId'] as String?) ?? '',
      projectName: (data['projectName'] as String?) ?? '-',
      latitude: lat,
      longitude: lng,
      destinationLat: (data['destinationLat'] as num?)?.toDouble(),
      destinationLng: (data['destinationLng'] as num?)?.toDouble(),
      status: (data['status'] as String?) ?? 'offline',
      hasIssue: (data['hasIssue'] as bool?) ?? false,
      issueType: data['issueType'] as String?,
      issueNote: data['issueNote'] as String?,
      lastUpdated: lastUpdated,
    );
  }

  bool get hasDestination => destinationLat != null && destinationLng != null;
}

class DeliveryProofModel {
  final String deliveryId;
  final String deliveryCode;
  final String driverUid;
  final String driverName;
  final String plateNumber;
  final String projectName;
  final String recipientName;
  final String photoBase64;
  final String signatureBase64;
  final DateTime? submittedAt;

  const DeliveryProofModel({
    required this.deliveryId,
    required this.deliveryCode,
    required this.driverUid,
    required this.driverName,
    required this.plateNumber,
    required this.projectName,
    required this.recipientName,
    required this.photoBase64,
    required this.signatureBase64,
    this.submittedAt,
  });

  factory DeliveryProofModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? <String, dynamic>{};
    final rawTime = data['submittedAt'];
    return DeliveryProofModel(
      deliveryId: (data['deliveryId'] as String?) ?? doc.id,
      deliveryCode: (data['deliveryCode'] as String?) ?? '-',
      driverUid: (data['driverUid'] as String?) ?? '',
      driverName: (data['driverName'] as String?) ?? '-',
      plateNumber: (data['plateNumber'] as String?) ?? '-',
      projectName: (data['projectName'] as String?) ?? '-',
      recipientName: (data['recipientName'] as String?) ?? '-',
      photoBase64: (data['photoBase64'] as String?) ?? '',
      signatureBase64: (data['signatureBase64'] as String?) ?? '',
      submittedAt: rawTime is Timestamp ? rawTime.toDate().toLocal() : null,
    );
  }
}
