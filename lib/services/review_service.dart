import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/review.dart';

class ReviewService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// All reviews of a book, newest first.
  static Stream<List<Review>> reviewsForBook(String bookId) {
    return _firestore
        .collection('reviews')
        .where('bookId', isEqualTo: bookId)
        .snapshots()
        .map((snapshot) {
          final reviews = snapshot.docs
              .map((doc) => Review.fromMap(doc.data(), doc.id))
              .toList();
          // Sorted here so the query needs no composite index.
          reviews.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return reviews;
        });
  }

  /// Create the user's review of a book, or replace the one they have.
  ///
  /// The book's `ratingAvg` and `ratingCount` change in the same transaction.
  /// Throws if anything could not be saved.
  static Future<void> saveReview({
    required String userId,
    required String userDisplayName,
    required String bookId,
    required int rating,
    required String text,
  }) async {
    final reviewRef = _firestore
        .collection('reviews')
        .doc('${userId}_$bookId');
    final bookRef = _firestore.collection('books').doc(bookId);

    await _firestore.runTransaction((txn) async {
      final oldReview = await txn.get(reviewRef);
      final book = await txn.get(bookRef);
      if (!book.exists) throw StateError('Book $bookId does not exist');

      final count = (book.data()?['ratingCount'] as num?)?.toInt() ?? 0;
      final average = (book.data()?['ratingAvg'] as num?)?.toDouble() ?? 0;
      final oldRating = (oldReview.data()?['rating'] as num?)?.toDouble();

      final replaces = oldRating != null && count > 0;
      final newCount = replaces ? count : count + 1;
      final newSum = average * count - (replaces ? oldRating : 0) + rating;

      txn.set(reviewRef, {
        'bookId': bookId,
        'userId': userId,
        'userDisplayName': userDisplayName,
        'rating': rating,
        'text': text.isEmpty ? null : text,
        'createdAt':
            oldReview.data()?['createdAt'] ?? FieldValue.serverTimestamp(),
        'updatedAt': oldReview.exists ? FieldValue.serverTimestamp() : null,
      });
      txn.update(bookRef, {
        'ratingAvg': (newSum / newCount).clamp(1.0, 5.0),
        'ratingCount': newCount,
      });
    });
  }
}
