import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/friend.dart';
import '../models/rental.dart';
import '../models/user.dart';
import 'user_service.dart';

/// Firestore backend for B2 Friends (aligned with docs/DATA_MODEL.md).
///
/// Collections used:
/// - `friendRequests/{minUid}_{maxUid}`
/// - `users/{uid}/friends/{friendUid}`
/// - `users/{uid}` (`displayName`, `usernameLower`, `shareActivity`)
/// - `rentals` & `reviews` (read only for friends whose `shareActivity` is true)
class FriendService {
  static FirebaseFirestore get _defaultFirestore => FirebaseFirestore.instance;

  static const String _usersCollection = 'users';
  static const String _requestsCollection = 'friendRequests';
  static const String _friendsSubcollection = 'friends';
  static const String _rentalsCollection = 'rentals';
  static const String _reviewsCollection = 'reviews';
  static const String _booksCollection = 'books';

  /// Deterministic sorted-pair document ID: `{minUid}_{maxUid}`.
  static String requestDocId(String uidA, String uidB) {
    final a = uidA.trim();
    final b = uidB.trim();
    if (a.isEmpty || b.isEmpty) {
      throw ArgumentError('Both user IDs must be non-empty.');
    }
    if (a == b) {
      throw ArgumentError('Cannot create a friend request to yourself.');
    }
    return a.compareTo(b) < 0 ? '${a}_$b' : '${b}_$a';
  }

  /// Send a friend request from [fromUid] to [toUid].
  ///
  /// Per docs/DATA_MODEL.md, re-requesting after a previous decline overwrites
  /// the same `{minUid}_{maxUid}` document back to `'pending'`.
  static Future<void> sendFriendRequest({
    required String fromUid,
    required String toUid,
    FirebaseFirestore? firestore,
  }) async {
    final db = firestore ?? _defaultFirestore;
    final reqId = requestDocId(fromUid, toUid);
    final reqRef = db.collection(_requestsCollection).doc(reqId);
    final friendRef = db
        .collection(_usersCollection)
        .doc(fromUid)
        .collection(_friendsSubcollection)
        .doc(toUid);

    await db.runTransaction((txn) async {
      final friendSnap = await txn.get(friendRef);
      if (friendSnap.exists) {
        throw StateError('You are already friends with this reader.');
      }

      final reqSnap = await txn.get(reqRef);
      if (reqSnap.exists) {
        final data = reqSnap.data() ?? const <String, dynamic>{};
        final status = data['status'] as String?;
        final existingFrom = data['fromUserId'] as String?;
        if (status == 'pending') {
          if (existingFrom == fromUid) {
            return; // Already sent by this user.
          }
          throw StateError(
            'This reader already sent you a friend request. Check Requests.',
          );
        }
      }

      txn.set(reqRef, {
        'fromUserId': fromUid,
        'toUserId': toUid,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'respondedAt': null,
      });
    });
  }

  /// Accept an incoming pending request from [requesterUid] to [currentUid].
  ///
  /// Deletes the `friendRequests` doc (so the pair can re-friend later if they
  /// ever unfriend) and writes symmetric `users/{uid}/friends/{friendUid}`
  /// edges in the same transaction.
  static Future<void> acceptFriendRequest({
    required String currentUid,
    required String requesterUid,
    FirebaseFirestore? firestore,
  }) async {
    final db = firestore ?? _defaultFirestore;
    final reqId = requestDocId(currentUid, requesterUid);
    final reqRef = db.collection(_requestsCollection).doc(reqId);
    final myEdgeRef = db
        .collection(_usersCollection)
        .doc(currentUid)
        .collection(_friendsSubcollection)
        .doc(requesterUid);
    final theirEdgeRef = db
        .collection(_usersCollection)
        .doc(requesterUid)
        .collection(_friendsSubcollection)
        .doc(currentUid);

    await db.runTransaction((txn) async {
      final reqSnap = await txn.get(reqRef);
      if (!reqSnap.exists) {
        throw StateError('Friend request no longer exists.');
      }
      final data = reqSnap.data() ?? const <String, dynamic>{};
      if (data['status'] != 'pending' ||
          data['toUserId'] != currentUid ||
          data['fromUserId'] != requesterUid) {
        throw StateError('Cannot accept this friend request.');
      }

      final now = FieldValue.serverTimestamp();
      txn.delete(reqRef);
      txn.set(myEdgeRef, {'since': now});
      txn.set(theirEdgeRef, {'since': now});
    });
  }

  /// Decline an incoming pending request from [requesterUid] to [currentUid].
  static Future<void> declineFriendRequest({
    required String currentUid,
    required String requesterUid,
    FirebaseFirestore? firestore,
  }) async {
    final db = firestore ?? _defaultFirestore;
    final reqId = requestDocId(currentUid, requesterUid);
    final reqRef = db.collection(_requestsCollection).doc(reqId);

    await db.runTransaction((txn) async {
      final reqSnap = await txn.get(reqRef);
      if (!reqSnap.exists) {
        throw StateError('Friend request no longer exists.');
      }
      final data = reqSnap.data() ?? const <String, dynamic>{};
      if (data['status'] != 'pending' ||
          data['toUserId'] != currentUid ||
          data['fromUserId'] != requesterUid) {
        throw StateError('Cannot decline this friend request.');
      }

      txn.update(reqRef, {
        'status': 'declined',
        'respondedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Cancel a pending request sent by [currentUid] to [targetUid].
  static Future<void> cancelFriendRequest({
    required String currentUid,
    required String targetUid,
    FirebaseFirestore? firestore,
  }) async {
    final db = firestore ?? _defaultFirestore;
    final reqId = requestDocId(currentUid, targetUid);
    final reqRef = db.collection(_requestsCollection).doc(reqId);

    await db.runTransaction((txn) async {
      final reqSnap = await txn.get(reqRef);
      if (!reqSnap.exists) return;
      final data = reqSnap.data() ?? const <String, dynamic>{};
      if (data['status'] != 'pending' || data['fromUserId'] != currentUid) {
        throw StateError('Cannot cancel this friend request.');
      }
      txn.delete(reqRef);
    });
  }

  /// Remove a friendship symmetrically from both users' `friends` subcollections.
  static Future<void> removeFriend({
    required String currentUid,
    required String friendUid,
    FirebaseFirestore? firestore,
  }) async {
    final db = firestore ?? _defaultFirestore;
    final batch = db.batch();
    batch.delete(
      db
          .collection(_usersCollection)
          .doc(currentUid)
          .collection(_friendsSubcollection)
          .doc(friendUid),
    );
    batch.delete(
      db
          .collection(_usersCollection)
          .doc(friendUid)
          .collection(_friendsSubcollection)
          .doc(currentUid),
    );
    await batch.commit();
  }

  /// Real-time stream of accepted friends for [uid].
  static Stream<List<FriendProfile>> watchFriends(
    String uid, {
    FirebaseFirestore? firestore,
  }) {
    final db = firestore ?? _defaultFirestore;
    return db
        .collection(_usersCollection)
        .doc(uid)
        .collection(_friendsSubcollection)
        .snapshots()
        .asyncMap((edgesSnap) async {
          final friends = <FriendProfile>[];
          for (final edge in edgesSnap.docs) {
            final friendUid = edge.id;
            final sinceRaw = edge.data()['since'];
            final since = sinceRaw is Timestamp ? sinceRaw.toDate() : null;

            final profile = await _loadUserProfile(
              db,
              friendUid,
              since: since,
            );
            if (profile != null) {
              friends.add(profile);
            }
          }
          friends.sort((a, b) => a.usernameLower.compareTo(b.usernameLower));
          return friends;
        });
  }

  /// Real-time stream of incoming pending friend requests for [uid].
  static Stream<List<FriendProfile>> watchIncomingRequests(
    String uid, {
    FirebaseFirestore? firestore,
  }) {
    final db = firestore ?? _defaultFirestore;
    return db
        .collection(_requestsCollection)
        .where('toUserId', isEqualTo: uid)
        .snapshots()
        .asyncMap((snap) async {
          final result = <FriendProfile>[];
          for (final doc in snap.docs) {
            final data = doc.data();
            if (data['status'] != 'pending') continue;
            final fromUid = (data['fromUserId'] as String?) ?? '';
            if (fromUid.isEmpty) continue;
            final profile = await _loadUserProfile(db, fromUid);
            if (profile != null) result.add(profile);
          }
          result.sort((a, b) => a.usernameLower.compareTo(b.usernameLower));
          return result;
        });
  }

  /// Real-time stream of outgoing pending friend requests sent by [uid].
  static Stream<List<FriendProfile>> watchOutgoingRequests(
    String uid, {
    FirebaseFirestore? firestore,
  }) {
    final db = firestore ?? _defaultFirestore;
    return db
        .collection(_requestsCollection)
        .where('fromUserId', isEqualTo: uid)
        .snapshots()
        .asyncMap((snap) async {
          final result = <FriendProfile>[];
          for (final doc in snap.docs) {
            final data = doc.data();
            if (data['status'] != 'pending') continue;
            final toUid = (data['toUserId'] as String?) ?? '';
            if (toUid.isEmpty) continue;
            final profile = await _loadUserProfile(db, toUid);
            if (profile != null) result.add(profile);
          }
          result.sort((a, b) => a.usernameLower.compareTo(b.usernameLower));
          return result;
        });
  }

  /// Load the user's accepted friends along with display names.
  static Future<List<FriendProfile>> getFriends(
    String uid, {
    FirebaseFirestore? firestore,
  }) async {
    final db = firestore ?? _defaultFirestore;
    final edgesSnap = await db
        .collection(_usersCollection)
        .doc(uid)
        .collection(_friendsSubcollection)
        .get();

    final friends = <FriendProfile>[];
    for (final edge in edgesSnap.docs) {
      final friendUid = edge.id;
      final sinceRaw = edge.data()['since'];
      final since = sinceRaw is Timestamp ? sinceRaw.toDate() : null;

      final profile = await _loadUserProfile(db, friendUid, since: since);
      if (profile != null) {
        friends.add(profile);
      }
    }

    friends.sort((a, b) => a.usernameLower.compareTo(b.usernameLower));
    return friends;
  }

  /// Load incoming pending friend requests for [uid].
  static Future<List<FriendProfile>> getIncomingRequests(
    String uid, {
    FirebaseFirestore? firestore,
  }) async {
    final db = firestore ?? _defaultFirestore;
    // Filter status client-side so no composite index is required.
    final snap = await db
        .collection(_requestsCollection)
        .where('toUserId', isEqualTo: uid)
        .get();

    final result = <FriendProfile>[];
    for (final doc in snap.docs) {
      final data = doc.data();
      if (data['status'] != 'pending') continue;
      final fromUid = (data['fromUserId'] as String?) ?? '';
      if (fromUid.isEmpty) continue;
      final profile = await _loadUserProfile(db, fromUid);
      if (profile != null) result.add(profile);
    }

    result.sort((a, b) => a.usernameLower.compareTo(b.usernameLower));
    return result;
  }

  /// Load outgoing pending friend requests sent by [uid].
  static Future<List<FriendProfile>> getOutgoingRequests(
    String uid, {
    FirebaseFirestore? firestore,
  }) async {
    final db = firestore ?? _defaultFirestore;
    // Filter status client-side so no composite index is required.
    final snap = await db
        .collection(_requestsCollection)
        .where('fromUserId', isEqualTo: uid)
        .get();

    final result = <FriendProfile>[];
    for (final doc in snap.docs) {
      final data = doc.data();
      if (data['status'] != 'pending') continue;
      final toUid = (data['toUserId'] as String?) ?? '';
      if (toUid.isEmpty) continue;
      final profile = await _loadUserProfile(db, toUid);
      if (profile != null) result.add(profile);
    }

    result.sort((a, b) => a.usernameLower.compareTo(b.usernameLower));
    return result;
  }

  /// Search discoverable readers by `usernameLower` prefix.
  static Future<List<FriendProfile>> searchReaders({
    required String currentUid,
    required String query,
    int limit = 20,
  }) async {
    final users = await UserService.searchReadersByUsername(
      query,
      excludeUid: currentUid,
      limit: limit,
    );
    return users
        .map(
          (u) => FriendProfile(
            uid: u.uid,
            displayName: u.displayName,
            usernameLower: u.usernameLower,
            shareActivity: u.shareActivity,
          ),
        )
        .toList();
  }

  /// Load a friend's currently reading books, past rentals, and recent reviews.
  ///
  /// Returns [FriendBooksSnapshot.private] when the friend has disabled
  /// `shareActivity`, without exposing any of their rentals or reviews.
  static Future<FriendBooksSnapshot> getFriendBooks(
    String friendUid, {
    FirebaseFirestore? firestore,
  }) async {
    final db = firestore ?? _defaultFirestore;
    final userDoc = await db.collection(_usersCollection).doc(friendUid).get();
    final userData = userDoc.data();
    final shareActivity = (userData?['shareActivity'] as bool?) ?? true;
    if (!shareActivity) {
      return const FriendBooksSnapshot.private();
    }

    final currentlyReading = <FriendBookEntry>[];
    final pastBooks = <FriendBookEntry>[];

    try {
      final rentalsSnap = await db
          .collection(_rentalsCollection)
          .where('userId', isEqualTo: friendUid)
          .get();

      final rentals = rentalsSnap.docs
          .map((doc) => Rental.fromMap(doc.data(), doc.id))
          .toList()
        ..sort((a, b) => b.rentalDate.compareTo(a.rentalDate));

      for (final rental in rentals) {
        final entry = FriendBookEntry(
          bookId: rental.bookId,
          bookTitle: rental.bookTitle.isNotEmpty
              ? rental.bookTitle
              : 'Untitled book',
          bookCoverUrl: rental.bookCoverUrl,
          status: rental.status,
          rentalDate: rental.rentalDate,
          dueDate: rental.dueDate,
          returnedDate: rental.returnedDate,
        );
        if (rental.status.toLowerCase() == 'active') {
          currentlyReading.add(entry);
        } else {
          pastBooks.add(entry);
        }
      }
    } catch (_) {
      // Rules or offline state may block reading another user's rentals.
    }

    final recentReviews = <FriendReviewEntry>[];
    final bookTitles = <String, String>{};
    try {
      final reviewsSnap = await db
          .collection(_reviewsCollection)
          .where('userId', isEqualTo: friendUid)
          .get();

      for (final doc in reviewsSnap.docs) {
        final data = doc.data();
        final bookId = (data['bookId'] as String?) ?? '';
        final rating = (data['rating'] as num?)?.toInt() ?? 0;
        if (bookId.isEmpty || rating <= 0) continue;

        final createdRaw = data['updatedAt'] ?? data['createdAt'];
        final createdAt = createdRaw is Timestamp
            ? createdRaw.toDate()
            : DateTime.now();

        final title = await _resolveBookTitle(db, bookId, bookTitles);
        recentReviews.add(
          FriendReviewEntry(
            reviewId: doc.id,
            bookId: bookId,
            bookTitle: title,
            rating: rating,
            text: (data['text'] as String?)?.trim(),
            createdAt: createdAt,
          ),
        );
      }
      recentReviews.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } catch (_) {
      // Reviews collection may not exist or rules may block reads.
    }

    return FriendBooksSnapshot(
      isPrivate: false,
      currentlyReading: currentlyReading,
      pastBooks: pastBooks,
      recentReviews: recentReviews,
    );
  }

  static Future<FriendProfile?> _loadUserProfile(
    FirebaseFirestore db,
    String uid, {
    DateTime? since,
  }) async {
    final doc = await db.collection(_usersCollection).doc(uid).get();
    if (!doc.exists || doc.data() == null) {
      return FriendProfile(
        uid: uid,
        displayName: 'Reader',
        usernameLower: 'reader',
        shareActivity: false,
        since: since,
      );
    }

    final user = UserModel.fromMap(doc.data()!, doc.id);
    return FriendProfile(
      uid: user.uid,
      displayName: user.displayName,
      usernameLower: user.usernameLower,
      shareActivity: user.shareActivity,
      since: since,
    );
  }

  static Future<String> _resolveBookTitle(
    FirebaseFirestore db,
    String bookId,
    Map<String, String> cache,
  ) async {
    final cached = cache[bookId];
    if (cached != null) return cached;

    try {
      final doc = await db.collection(_booksCollection).doc(bookId).get();
      final title = (doc.data()?['title'] as String?)?.trim();
      final resolved =
          title != null && title.isNotEmpty ? title : 'Untitled book';
      cache[bookId] = resolved;
      return resolved;
    } catch (_) {
      return 'Untitled book';
    }
  }
}
