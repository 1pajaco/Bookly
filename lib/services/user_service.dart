import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/user.dart';

class UserService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static const String _collectionName = 'users';

  /// Create a new user document in Firestore
  static Future<void> createUser({
    required String uid,
    required String email,
    String? displayName,
  }) async {
    try {
      final user = UserModel(
        uid: uid,
        email: email,
        createdAt: DateTime.now(),
        role: 'user', // Default role for all new users
        libraryId: null,
        displayName: displayName,
        shareActivity: true,
      );

      await _firestore.collection(_collectionName).doc(uid).set(user.toMap());
      print('User document created for $email with role: user');
    } catch (e) {
      print('Error creating user document: $e');
    }
  }

  /// Ensure an existing user's document has `displayName`, `usernameLower`,
  /// and `shareActivity` populated so pre-migration accounts appear in
  /// reader search and have an explicit privacy preference.
  static Future<void> ensureProfileFields({
    required String uid,
    required String email,
  }) async {
    try {
      final docRef = _firestore.collection(_collectionName).doc(uid);
      final doc = await docRef.get();
      if (!doc.exists) {
        await createUser(uid: uid, email: email);
        return;
      }

      final data = doc.data() ?? const <String, dynamic>{};
      final updates = <String, dynamic>{};
      final storedDisplay = (data['displayName'] as String?)?.trim();
      final effectiveDisplay =
          storedDisplay != null && storedDisplay.isNotEmpty
              ? storedDisplay
              : UserModel.deriveDisplayName(email);

      if (storedDisplay == null || storedDisplay.isEmpty) {
        updates['displayName'] = effectiveDisplay;
      }

      final storedLower = (data['usernameLower'] as String?)?.trim();
      if (storedLower == null || storedLower.isEmpty) {
        updates['usernameLower'] = effectiveDisplay.toLowerCase();
      }

      if (data['shareActivity'] is! bool) {
        updates['shareActivity'] = true;
      }

      if (updates.isNotEmpty) {
        await docRef.set(updates, SetOptions(merge: true));
      }
    } catch (e) {
      print('Error ensuring user profile fields: $e');
    }
  }

  /// Read whether the user shares reading activity with friends.
  /// Defaults to `true` when the field is absent.
  static Future<bool> getShareActivity(String uid) async {
    final doc = await _firestore.collection(_collectionName).doc(uid).get();
    final value = doc.data()?['shareActivity'];
    return value is bool ? value : true;
  }

  /// Update whether the user shares reading activity with friends.
  /// Throws on failure so callers can roll back optimistic UI state.
  static Future<void> setShareActivity({
    required String uid,
    required bool shareActivity,
  }) async {
    await _firestore
        .collection(_collectionName)
        .doc(uid)
        .set({'shareActivity': shareActivity}, SetOptions(merge: true));
  }

  /// Prefix-search readers by `usernameLower` (never querying or exposing
  /// `email`, per docs/DATA_MODEL.md).
  static Future<List<UserModel>> searchReadersByUsername(
    String query, {
    String? excludeUid,
    int limit = 20,
  }) async {
    final lower = query.trim().toLowerCase();
    Query<Map<String, dynamic>> ref = _firestore.collection(_collectionName);

    if (lower.isNotEmpty) {
      ref = ref
          .where('usernameLower', isGreaterThanOrEqualTo: lower)
          .where('usernameLower', isLessThan: '$lower\uf8ff')
          .orderBy('usernameLower');
    } else {
      ref = ref.orderBy('usernameLower');
    }

    final snapshot = await ref.limit(limit).get();
    return snapshot.docs
        .map((doc) => UserModel.fromMap(doc.data(), doc.id))
        .where(
          (user) =>
              user.uid != excludeUid &&
              user.role == 'user' &&
              user.usernameLower.isNotEmpty,
        )
        .toList();
  }

  /// Get a user by UID
  static Future<UserModel?> getUser(String uid) async {
    try {
      final doc = await _firestore.collection(_collectionName).doc(uid).get();
      if (doc.exists) {
        return UserModel.fromMap(doc.data()!, doc.id);
      }
      return null;
    } catch (e) {
      print('Error getting user: $e');
      return null;
    }
  }

  /// Check if a user is a librarian
  static Future<bool> isLibrarian(String uid) async {
    try {
      final user = await getUser(uid);
      return user?.role == 'librarian';
    } catch (e) {
      print('Error checking librarian status: $e');
      return false;
    }
  }

  /// Get the library ID for a librarian
  static Future<String?> getLibrarianLibraryId(String uid) async {
    try {
      final user = await getUser(uid);
      if (user?.role == 'librarian') {
        return user?.libraryId;
      }
      return null;
    } catch (e) {
      print('Error getting librarian library ID: $e');
      return null;
    }
  }

  /// Update user role (admin function)
  static Future<void> updateUserRole({
    required String uid,
    required String role,
    String? libraryId,
  }) async {
    try {
      await _firestore.collection(_collectionName).doc(uid).update({
        'role': role,
        'libraryId': libraryId,
      });
    } catch (e) {
      print('Error updating user role: $e');
    }
  }

  /// Get all users (admin function)
  static Future<List<UserModel>> getAllUsers() async {
    try {
      final snapshot = await _firestore.collection(_collectionName).get();
      return snapshot.docs
          .map((doc) => UserModel.fromMap(doc.data(), doc.id))
          .toList();
    } catch (e) {
      print('Error getting all users: $e');
      return [];
    }
  }

  /// Search for users by username/email or UID
  // TODO(security): this downloads every user's email and UID to the client.
  // Replace it with a server-side prefix query, e.g.
  //   .where('email', isGreaterThanOrEqualTo: query)
  //   .where('email', isLessThan: '$query\uf8ff')
  //   .limit(20)
  // (store a lowercased email field, because range queries are case-sensitive)
  // and search a public profile collection that holds no email addresses for
  // anything shown to ordinary readers (see publicProfiles in firestore.rules).
  static Future<List<UserModel>> searchUsers(String query) async {
    try {
      if (query.isEmpty) {
        return [];
      }

      final snapshot = await _firestore.collection(_collectionName).get();
      final users = snapshot.docs.map((doc) => UserModel.fromMap(doc.data(), doc.id)).toList();

      // Filter by email or UID (case-insensitive for email)
      final lowerQuery = query.toLowerCase();
      return users
          .where((user) =>
              user.email.toLowerCase().contains(lowerQuery) || 
              user.uid.toLowerCase().contains(lowerQuery))
          .toList();
    } catch (e) {
      print('Error searching users: $e');
      return [];
    }
  }
}
