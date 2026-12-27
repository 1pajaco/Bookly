import 'package:cloud_firestore/cloud_firestore.dart';

class Review {
  final String? id;
  final String bookId;
  final String userId;
  final String? userDisplayName;
  final int rating;
  final String? text;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  Review({
    this.id,
    required this.bookId,
    required this.userId,
    this.userDisplayName,
    required this.rating,
    this.text,
    this.createdAt,
    this.updatedAt,
  });

  static String docId(String userId, String bookId) => '${userId}_$bookId';

  Map<String, dynamic> toCreateMap() {
    return {
      'bookId': bookId,
      'userId': userId,
      'userDisplayName': userDisplayName,
      'rating': rating,
      'text': text,
      'createdAt': FieldValue.serverTimestamp(),
    };
  }

  Map<String, dynamic> toUpdateMap() {
    return {
      if (userDisplayName != null) 'userDisplayName': userDisplayName,
      'rating': rating,
      'text': text,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  factory Review.fromMap(Map<String, dynamic> map, String docId) {
    return Review(
      id: docId,
      bookId: map['bookId'] ?? '',
      userId: map['userId'] ?? '',
      userDisplayName: map['userDisplayName'],
      rating: (map['rating'] as num?)?.toInt() ?? 0,
      text: map['text'],
      createdAt: (map['createdAt'] as Timestamp?)?.toDate(),
      updatedAt: (map['updatedAt'] as Timestamp?)?.toDate(),
    );
  }
}
