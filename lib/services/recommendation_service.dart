import 'package:cloud_firestore/cloud_firestore.dart';

/// Reads what `recommender/run_job.py` calculated. The app never writes here.
class RecommendationService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// Book IDs picked for this user, best first. Empty if there are none yet.
  static Future<List<String>> forUser(String userId) => _bookIds(userId);

  /// Book IDs most readers liked, for users without their own list.
  static Future<List<String>> popular() => _bookIds('popular');

  static Future<List<String>> _bookIds(String docId) async {
    final doc = await _firestore.collection('recommendations').doc(docId).get();
    final books = doc.data()?['books'] as List<dynamic>? ?? const [];
    return [for (final book in books) book['bookId'] as String];
  }
}
