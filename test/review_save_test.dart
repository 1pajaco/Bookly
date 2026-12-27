import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namer_app/models/review.dart';
import 'package:namer_app/widgets/review_section.dart';

void main() {
  group('Review.docId', () {
    test('composes the deterministic {userId}_{bookId} id', () {
      expect(Review.docId('user123', 'book456'), 'user123_book456');
    });
  });

  group('ReviewItemMock.fromReview mapping', () {
    test('fills display defaults for null fields', () {
      final item = ReviewItemMock.fromReview(
        Review(bookId: 'b', userId: 'u', rating: 4),
      );

      expect(item.id, 'u_b');
      expect(item.userDisplayName, 'Reader');
      expect(item.createdAt, isNotNull);
      expect(item.updatedAt, isNull);
      expect(item.rating, 4);
    });

    test('carries through real values', () {
      final created = DateTime(2024, 1, 2);
      final updated = DateTime(2024, 3, 4);
      final item = ReviewItemMock.fromReview(Review(
        id: 'u_b',
        bookId: 'b',
        userId: 'u',
        userDisplayName: 'ana',
        rating: 5,
        text: 'great',
        createdAt: created,
        updatedAt: updated,
      ));

      expect(item.userDisplayName, 'ana');
      expect(item.text, 'great');
      expect(item.createdAt, created);
      expect(item.updatedAt, updated);
    });
  });

  group('Review maps', () {
    test('create map carries the schema fields and a server timestamp', () {
      final map = Review(
        bookId: 'b1',
        userId: 'u1',
        userDisplayName: 'ana',
        rating: 4,
        text: 'nice',
      ).toCreateMap();

      expect(map['bookId'], 'b1');
      expect(map['userId'], 'u1');
      expect(map['userDisplayName'], 'ana');
      expect(map['rating'], 4);
      expect(map['text'], 'nice');
      expect(map.containsKey('createdAt'), isTrue);
      expect(map.containsKey('updatedAt'), isFalse);
    });

    test('update map sets updatedAt and omits createdAt', () {
      final map = Review(
        bookId: 'b1',
        userId: 'u1',
        rating: 5,
      ).toUpdateMap();

      expect(map.containsKey('updatedAt'), isTrue);
      expect(map.containsKey('createdAt'), isFalse);
    });
  });

  Widget harness(ReviewSection section) =>
      MaterialApp(home: Scaffold(body: SingleChildScrollView(child: section)));

  group('ReviewSection submit', () {
    testWidgets('a failing save shows the error and does not add the review',
        (tester) async {
      await tester.pumpWidget(harness(ReviewSection(
        bookId: 'b1',
        canReview: true,
        currentUsername: 'me',
        currentUserId: 'me',
        reviews: const [],
        onSubmitReview: (rating, comment) async =>
            throw Exception('save failed'),
      )));

      await tester.enterText(find.byType(TextField), 'great book');
      await tester.tap(find.text('Post Review'));
      await tester.pumpAndSettle();

      expect(find.text('Your review was not saved. Try again.'), findsOneWidget);
      expect(find.text('great book'), findsOneWidget);
      expect(find.text('No reviews yet. Yours would be the first.'),
          findsOneWidget);
    });

    testWidgets('a successful save posts the review optimistically',
        (tester) async {
      await tester.pumpWidget(harness(ReviewSection(
        bookId: 'b1',
        canReview: true,
        currentUsername: 'me',
        currentUserId: 'me',
        reviews: const [],
        onSubmitReview: (rating, comment) async {},
      )));

      await tester.enterText(find.byType(TextField), 'loved it');
      await tester.tap(find.text('Post Review'));
      await tester.pumpAndSettle();

      expect(find.text('Review posted.'), findsOneWidget);
      expect(find.text('loved it'), findsNWidgets(2));
    });
  });
}
