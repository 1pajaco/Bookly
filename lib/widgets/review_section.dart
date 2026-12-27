import 'package:flutter/material.dart';

import '../models/review.dart';

class ReviewItemMock {
  final String id;
  final String userId;
  final String userDisplayName;
  final int rating;
  final String? text;
  final DateTime createdAt;
  final DateTime? updatedAt;
  int likesCount;
  bool isLikedByMe;

  ReviewItemMock({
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

  factory ReviewItemMock.fromReview(Review r) => ReviewItemMock(
    id: r.id ?? Review.docId(r.userId, r.bookId),
    userId: r.userId,
    userDisplayName: r.userDisplayName ?? 'Reader',
    rating: r.rating,
    text: r.text,
    createdAt: r.createdAt ?? DateTime.now(),
    updatedAt: r.updatedAt,
  );
}

List<ReviewItemMock> mockReviews(String bookId) => [
  ReviewItemMock(
    id: 'u1_$bookId',
    userId: 'u1',
    userDisplayName: 'ana.k',
    rating: 5,
    text:
        'Incredible pacing and world-building. Picked it up at the central '
        'library and finished it in two days.',
    createdAt: DateTime.now().subtract(const Duration(days: 3)),
    likesCount: 12,
    isLikedByMe: true,
  ),
  ReviewItemMock(
    id: 'u2_$bookId',
    userId: 'u2',
    userDisplayName: 'marko_reads',
    rating: 4,
    text:
        'Great read overall, though the middle chapters slow down slightly '
        'before the finale.',
    createdAt: DateTime.now().subtract(const Duration(days: 9)),
    likesCount: 5,
  ),
];

/// Star rating summary, review composer/editor, and review list for one book.
///
/// Backend wiring (aligned with docs/DATA_MODEL.md):
/// - Document ID is `{userId}_{bookId}` (one review per user per book; edits
///   overwrite the same doc and set `updatedAt`).
/// - Fields: `bookId`, `userId`, `userDisplayName`, `rating` (1-5), `text?`,
///   `createdAt`, `updatedAt?`.
class ReviewSection extends StatefulWidget {
  final String bookId;
  final bool canReview;
  final bool canLike;
  final String currentUsername;
  final String? currentUserId;
  final String cannotReviewMessage;
  final List<ReviewItemMock>? reviews;
  final Future<void> Function(int rating, String comment)? onSubmitReview;
  final Future<void> Function(String reviewId, bool liked)? onToggleLike;

  const ReviewSection({
    super.key,
    required this.bookId,
    required this.canReview,
    required this.currentUsername,
    this.currentUserId,
    this.canLike = true,
    this.cannotReviewMessage = 'Log in to write a review.',
    this.reviews,
    this.onSubmitReview,
    this.onToggleLike,
  });

  @override
  State<ReviewSection> createState() => _ReviewSectionState();
}

class _ReviewSectionState extends State<ReviewSection> {
  static const int _maxCommentLength = 2000;

  final TextEditingController _commentCtrl = TextEditingController();
  int _selectedRating = 5;
  bool _submitting = false;

  late List<ReviewItemMock> _reviews = List.of(
    widget.reviews ?? mockReviews(widget.bookId),
  );

  @override
  void initState() {
    super.initState();
    _syncComposerWithExistingReview();
  }

  @override
  void didUpdateWidget(ReviewSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.bookId != oldWidget.bookId ||
        !identical(widget.reviews, oldWidget.reviews)) {
      _reviews = List.of(widget.reviews ?? mockReviews(widget.bookId));
      _syncComposerWithExistingReview();
    }
  }

  int get _existingReviewIndex => _reviews.indexWhere((r) {
    if (widget.currentUserId != null && widget.currentUserId!.isNotEmpty) {
      return r.userId == widget.currentUserId;
    }
    return r.userDisplayName == widget.currentUsername;
  });

  bool get _hasReviewed => _existingReviewIndex != -1;

  void _syncComposerWithExistingReview() {
    final idx = _existingReviewIndex;
    if (idx != -1) {
      final existing = _reviews[idx];
      _selectedRating = existing.rating;
      _commentCtrl.text = existing.text ?? '';
    } else {
      _selectedRating = 5;
      _commentCtrl.clear();
    }
  }

  double get _averageRating {
    if (_reviews.isEmpty) return 0.0;
    final sum = _reviews.fold<int>(0, (acc, r) => acc + r.rating);
    return sum / _reviews.length;
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _handleSubmit() async {
    final text = _commentCtrl.text.trim();
    final rating = _selectedRating;
    final isEdit = _hasReviewed;

    setState(() => _submitting = true);
    try {
      await widget.onSubmitReview?.call(rating, text);
      if (!mounted) return;
      setState(() {
        final idx = _existingReviewIndex;
        final uid = widget.currentUserId ?? widget.currentUsername;
        if (idx != -1) {
          final prev = _reviews[idx];
          _reviews[idx] = ReviewItemMock(
            id: prev.id,
            userId: prev.userId,
            userDisplayName: widget.currentUsername,
            rating: rating,
            text: text.isEmpty ? null : text,
            createdAt: prev.createdAt,
            updatedAt: DateTime.now(),
            likesCount: prev.likesCount,
            isLikedByMe: prev.isLikedByMe,
          );
        } else {
          _reviews.insert(
            0,
            ReviewItemMock(
              id: '${uid}_${widget.bookId}',
              userId: uid,
              userDisplayName: widget.currentUsername,
              rating: rating,
              text: text.isEmpty ? null : text,
              createdAt: DateTime.now(),
            ),
          );
        }
      });
      _showMessage(isEdit ? 'Review updated.' : 'Review posted.');
    } catch (_) {
      if (!mounted) return;
      _showMessage('Your review was not saved. Try again.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _toggleLike(ReviewItemMock review) async {
    void flip() {
      review.isLikedByMe = !review.isLikedByMe;
      review.likesCount += review.isLikedByMe ? 1 : -1;
    }

    setState(flip);
    try {
      await widget.onToggleLike?.call(review.id, review.isLikedByMe);
    } catch (_) {
      if (!mounted) return;
      setState(flip);
      _showMessage('Your like was not saved. Try again.');
    }
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.bold,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSummary(theme),
        const SizedBox(height: 16),
        _buildComposer(theme, titleStyle),
        const SizedBox(height: 16),
        Text('Community Reviews', style: titleStyle),
        const SizedBox(height: 8),
        if (_reviews.isEmpty)
          const Text('No reviews yet. Yours would be the first.'),
        for (final review in _reviews) _buildReview(theme, review),
      ],
    );
  }

  Widget _stars(num filled, double size) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (i) {
        return Icon(
          i < filled ? Icons.star : Icons.star_border,
          color: Colors.amber,
          size: size,
        );
      }),
    );
  }

  Widget _buildSummary(ThemeData theme) {
    final avg = _averageRating;
    final count = _reviews.length;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  count == 0 ? '-' : avg.toStringAsFixed(1),
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                _stars(avg.round(), 18),
                const SizedBox(height: 4),
                Text(
                  count == 1 ? '1 review' : '$count reviews',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Column(
                children: List.generate(5, (index) {
                  final star = 5 - index;
                  final n = _reviews.where((r) => r.rating == star).length;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Text('$star', style: const TextStyle(fontSize: 12)),
                        const Icon(Icons.star, size: 12, color: Colors.amber),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: count == 0 ? 0.0 : n / count,
                              minHeight: 6,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 20,
                          child: Text(
                            '$n',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildComposer(ThemeData theme, TextStyle? titleStyle) {
    if (!widget.canReview) return Text(widget.cannotReviewMessage);
    final isEdit = _hasReviewed;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isEdit ? 'Edit Your Review' : 'Write a Review',
              style: titleStyle,
            ),
            const SizedBox(height: 8),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Your rating: '),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(5, (index) {
                    final value = index + 1;
                    return IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: value == 1 ? '1 star' : '$value stars',
                      onPressed: () => setState(() => _selectedRating = value),
                      icon: Icon(
                        value <= _selectedRating
                            ? Icons.star
                            : Icons.star_border,
                        color: Colors.amber,
                      ),
                    );
                  }),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _commentCtrl,
              maxLines: 3,
              maxLength: _maxCommentLength,
              decoration: const InputDecoration(
                hintText: 'Share your thoughts about this book (optional)...',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _submitting ? null : _handleSubmit,
                icon: Icon(isEdit ? Icons.check : Icons.send, size: 18),
                label: Text(isEdit ? 'Update Review' : 'Post Review'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReview(ThemeData theme, ReviewItemMock review) {
    final date = review.updatedAt ?? review.createdAt;
    final dateText =
        '${date.year}-${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}'
        '${review.updatedAt != null ? ' (edited)' : ''}';
    final body = review.text?.trim() ?? '';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  child: Text(
                    review.userDisplayName.isEmpty
                        ? '?'
                        : review.userDisplayName[0].toUpperCase(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        review.userDisplayName,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      _stars(review.rating, 14),
                    ],
                  ),
                ),
                Text(dateText, style: theme.textTheme.bodySmall),
              ],
            ),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(body, style: const TextStyle(height: 1.4)),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: widget.canLike ? () => _toggleLike(review) : null,
                icon: Icon(
                  review.isLikedByMe ? Icons.thumb_up : Icons.thumb_up_outlined,
                  size: 16,
                ),
                label: Text('Helpful (${review.likesCount})'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}