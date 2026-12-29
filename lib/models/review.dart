import 'package:cloud_firestore/cloud_firestore.dart';

/// One document of `reviews` (docs/DATA_MODEL.md), ID `{userId}_{bookId}`.
class Review {
  final String id;
  final String userId;
  final String userDisplayName;
  final int rating;
  final String? text;
  final DateTime createdAt;
  final DateTime? updatedAt;

  // TODO(backend): likes are not stored yet.
  int likesCount;
  bool isLikedByMe;

  Review({
    required this.id,
    required this.userId,
    required this.userDisplayName,
    required this.rating,
    this.text,
    required this.createdAt,
    this.updatedAt,
    this.likesCount = 0,
    this.isLikedByMe = false,
  });

  factory Review.fromMap(Map<String, dynamic> map, String docId) {
    return Review(
      id: docId,
      userId: map['userId'] ?? '',
      userDisplayName: map['userDisplayName'] ?? 'Reader',
      rating: (map['rating'] as num?)?.toInt() ?? 0,
      text: map['text'],
      createdAt: (map['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      updatedAt: (map['updatedAt'] as Timestamp?)?.toDate(),
    );
  }
}
