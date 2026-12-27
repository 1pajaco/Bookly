import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namer_app/services/review_service.dart';

void main() {
  late FakeFirebaseFirestore db;

  setUp(() => db = FakeFirebaseFirestore());

  group('ReviewService.saveReview persistence', () {
    test('writes to reviews/{uid}_{bookId} with the schema fields', () async {
      await ReviewService.saveReview(
        userId: 'user1',
        bookId: 'book9',
        rating: 5,
        text: 'A wonderful read',
        userDisplayName: 'ana',
        db: db,
      );

      final doc = await db.collection('reviews').doc('user1_book9').get();

      expect(doc.exists, isTrue, reason: 'doc id must be {uid}_{bookId}');
      final data = doc.data()!;
      expect(data['bookId'], 'book9');
      expect(data['userId'], 'user1');
      expect(data['userDisplayName'], 'ana');
      expect(data['rating'], 5);
      expect(data['text'], 'A wonderful read');
      expect(data['createdAt'], isNotNull);
      expect(data.containsKey('updatedAt'), isFalse);
    });

    test('blank comment is stored as null text', () async {
      await ReviewService.saveReview(
        userId: 'u',
        bookId: 'b',
        rating: 3,
        text: '   ',
        db: db,
      );

      final doc = await db.collection('reviews').doc('u_b').get();
      expect(doc.data()!['text'], isNull);
    });

    test('a second save edits the same doc: preserves createdAt, sets updatedAt',
        () async {
      await ReviewService.saveReview(
        userId: 'u', bookId: 'b', rating: 2, text: 'meh', db: db,
      );
      final created = (await db.collection('reviews').doc('u_b').get()).data()!;
      final createdAt = created['createdAt'];

      await ReviewService.saveReview(
        userId: 'u', bookId: 'b', rating: 4, text: 'grew on me', db: db,
      );

      final all = await db.collection('reviews').get();
      expect(all.docs.length, 1);

      final edited = (await db.collection('reviews').doc('u_b').get()).data()!;
      expect(edited['rating'], 4);
      expect(edited['text'], 'grew on me');
      expect(edited['createdAt'], createdAt, reason: 'createdAt is preserved');
      expect(edited['updatedAt'], isNotNull, reason: 'updatedAt is set on edit');
    });

    test('editing without a display name does not clobber the stored one',
        () async {
      await ReviewService.saveReview(
        userId: 'u', bookId: 'b', rating: 5, userDisplayName: 'ana', db: db,
      );
      await ReviewService.saveReview(
        userId: 'u', bookId: 'b', rating: 3, db: db,
      );

      final data = (await db.collection('reviews').doc('u_b').get()).data()!;
      expect(data['userDisplayName'], 'ana', reason: 'name is preserved');
      expect(data['rating'], 3);
    });

    test('two users reviewing one book produce two distinct docs', () async {
      await ReviewService.saveReview(
        userId: 'alice', bookId: 'b', rating: 5, db: db,
      );
      await ReviewService.saveReview(
        userId: 'bob', bookId: 'b', rating: 1, db: db,
      );

      final all = await db.collection('reviews').get();
      expect(all.docs.map((d) => d.id).toSet(), {'alice_b', 'bob_b'});
    });

    test('rejects an out-of-range rating without writing', () async {
      expect(
        () => ReviewService.saveReview(
            userId: 'u', bookId: 'b', rating: 6, db: db),
        throwsA(isA<ArgumentError>()),
      );
      final all = await db.collection('reviews').get();
      expect(all.docs, isEmpty);
    });

    test('getReviewsForBook returns the saved review', () async {
      await ReviewService.saveReview(
        userId: 'u', bookId: 'b', rating: 5, text: 'hi', db: db,
      );

      final reviews = await ReviewService.getReviewsForBook('b', db: db);
      expect(reviews, hasLength(1));
      expect(reviews.first.id, 'u_b');
      expect(reviews.first.rating, 5);
    });
  });
}
