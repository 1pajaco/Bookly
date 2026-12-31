class FriendProfile {
  final String uid;
  final String displayName;
  final String usernameLower;
  final bool shareActivity;
  final DateTime? since;

  FriendProfile({
    required this.uid,
    required this.displayName,
    String? usernameLower,
    this.shareActivity = true,
    this.since,
  }) : usernameLower = (usernameLower ?? displayName).toLowerCase();

  FriendProfile copyWith({
    String? uid,
    String? displayName,
    String? usernameLower,
    bool? shareActivity,
    DateTime? since,
  }) {
    final nextDisplay = displayName ?? this.displayName;
    return FriendProfile(
      uid: uid ?? this.uid,
      displayName: nextDisplay,
      usernameLower: usernameLower ?? nextDisplay.toLowerCase(),
      shareActivity: shareActivity ?? this.shareActivity,
      since: since ?? this.since,
    );
  }
}

class FriendBookEntry {
  final String bookId;
  final String bookTitle;
  final String bookCoverUrl;
  final String status; // 'active' or 'returned'
  final DateTime rentalDate;
  final DateTime dueDate;
  final DateTime? returnedDate;

  const FriendBookEntry({
    required this.bookId,
    required this.bookTitle,
    required this.bookCoverUrl,
    required this.status,
    required this.rentalDate,
    required this.dueDate,
    this.returnedDate,
  });
}

class FriendReviewEntry {
  final String reviewId;
  final String bookId;
  final String bookTitle;
  final int rating;
  final String? text;
  final DateTime createdAt;

  const FriendReviewEntry({
    required this.reviewId,
    required this.bookId,
    required this.bookTitle,
    required this.rating,
    this.text,
    required this.createdAt,
  });
}

class FriendBooksSnapshot {
  final bool isPrivate;
  final List<FriendBookEntry> currentlyReading;
  final List<FriendBookEntry> pastBooks;
  final List<FriendReviewEntry> recentReviews;

  const FriendBooksSnapshot({
    this.isPrivate = false,
    this.currentlyReading = const [],
    this.pastBooks = const [],
    this.recentReviews = const [],
  });

  const FriendBooksSnapshot.private()
    : isPrivate = true,
      currentlyReading = const [],
      pastBooks = const [],
      recentReviews = const [];

  bool get isEmpty =>
      currentlyReading.isEmpty && pastBooks.isEmpty && recentReviews.isEmpty;
}
