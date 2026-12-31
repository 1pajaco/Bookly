import 'package:cloud_firestore/cloud_firestore.dart';

class UserModel {
  final String uid;
  final String email;
  final DateTime createdAt;
  final String role; // 'user', 'librarian', 'admin'
  final String? libraryId; // For librarians, which library they manage
  final String displayName;
  final String usernameLower;
  final bool shareActivity;

  UserModel({
    required this.uid,
    required this.email,
    required this.createdAt,
    this.role = 'user',
    this.libraryId,
    String? displayName,
    String? usernameLower,
    this.shareActivity = true,
  }) : displayName = _resolveDisplayName(displayName, email),
       usernameLower = _resolveUsernameLower(usernameLower, displayName, email);

  static String deriveDisplayName(String email) {
    final trimmed = email.trim();
    if (trimmed.isEmpty) return 'Reader';
    final local = trimmed.split('@').first.trim();
    return local.isNotEmpty ? local : 'Reader';
  }

  static String _resolveDisplayName(String? displayName, String email) {
    final trimmed = displayName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return deriveDisplayName(email);
  }

  static String _resolveUsernameLower(
    String? usernameLower,
    String? displayName,
    String email,
  ) {
    final trimmed = usernameLower?.trim().toLowerCase();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return _resolveDisplayName(displayName, email).toLowerCase();
  }

  /// Convert UserModel to Firestore document
  Map<String, dynamic> toMap() {
    return {
      'email': email,
      'createdAt': Timestamp.fromDate(createdAt),
      'role': role,
      'libraryId': libraryId,
      'displayName': displayName,
      'usernameLower': usernameLower,
      'shareActivity': shareActivity,
    };
  }

  /// Create UserModel from Firestore document
  factory UserModel.fromMap(Map<String, dynamic> map, String uid) {
    final email = (map['email'] as String?) ?? '';
    final createdAtRaw = map['createdAt'];
    final createdAt = createdAtRaw is Timestamp
        ? createdAtRaw.toDate()
        : DateTime.now();

    return UserModel(
      uid: uid,
      email: email,
      createdAt: createdAt,
      role: (map['role'] as String?) ?? 'user',
      libraryId: map['libraryId'] as String?,
      displayName: map['displayName'] as String?,
      usernameLower: map['usernameLower'] as String?,
      shareActivity: (map['shareActivity'] as bool?) ?? true,
    );
  }

  /// Create a copy of UserModel with modified fields
  UserModel copyWith({
    String? uid,
    String? email,
    DateTime? createdAt,
    String? role,
    String? libraryId,
    String? displayName,
    String? usernameLower,
    bool? shareActivity,
  }) {
    final nextEmail = email ?? this.email;
    final nextDisplayName = displayName ?? this.displayName;
    return UserModel(
      uid: uid ?? this.uid,
      email: nextEmail,
      createdAt: createdAt ?? this.createdAt,
      role: role ?? this.role,
      libraryId: libraryId ?? this.libraryId,
      displayName: nextDisplayName,
      usernameLower: usernameLower ?? nextDisplayName.toLowerCase(),
      shareActivity: shareActivity ?? this.shareActivity,
    );
  }
}
