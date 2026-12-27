import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/review.dart';

class ReviewService {
  static const String _collectionName = 'reviews';

  static Future<void> saveReview({
    required String userId,
    required String bookId,
    required int rating,
    String? text,
    String? userDisplayName,
    FirebaseFirestore? db,
  }) async {
    final firestore = db ?? FirebaseFirestore.instance;
    if (userId.isEmpty || bookId.isEmpty) {
      throw ArgumentError('userId and bookId are required to save a review.');
    }
    if (rating < 1 || rating > 5) {
      throw ArgumentError('rating must be between 1 and 5 (got $rating).');
    }

    final normalizedText = (text != null && text.trim().isNotEmpty)
        ? text.trim()
        : null;

    final review = Review(
      bookId: bookId,
      userId: userId,
      userDisplayName: userDisplayName,
      rating: rating,
      text: normalizedText,
    );

    final docRef = firestore
        .collection(_collectionName)
        .doc(Review.docId(userId, bookId));

    await firestore.runTransaction((txn) async {
      final snapshot = await txn.get(docRef);
      if (snapshot.exists) {
        txn.update(docRef, review.toUpdateMap());
      } else {
        txn.set(docRef, review.toCreateMap());
      }
    });
  }

  static Future<List<Review>> getReviewsForBook(
    String bookId, {
    FirebaseFirestore? db,
  }) async {
    final firestore = db ?? FirebaseFirestore.instance;
    final snapshot = await firestore
        .collection(_collectionName)
        .where('bookId', isEqualTo: bookId)
        .get();

    final reviews = snapshot.docs
        .map((doc) => Review.fromMap(doc.data(), doc.id))
        .toList();

    reviews.sort((a, b) {
      final aDate = a.updatedAt ?? a.createdAt;
      final bDate = b.updatedAt ?? b.createdAt;
      if (aDate == null || bDate == null) return 0;
      return bDate.compareTo(aDate);
    });

    return reviews;
  }
}
