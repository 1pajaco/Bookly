import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namer_app/models/rental.dart';
import 'package:namer_app/pages/history_page.dart';

void main() {
  Rental makeRental({
    required String id,
    required String title,
    String? libraryId,
    DateTime? returnedDate,
    String status = 'active',
  }) {
    return Rental(
      id: id,
      userId: 'user-1',
      bookId: 'book-$id',
      libraryId: libraryId,
      bookTitle: title,
      bookCoverUrl: '',
      rentalDate: DateTime(2026, 12, 1),
      dueDate: DateTime(2026, 12, 16),
      returnedDate: returnedDate,
      status: status,
    );
  }

  testWidgets('displays borrowed library name and caches repeated lookups', (
    tester,
  ) async {
    var loadCount = 0;
    final rentals = [
      makeRental(id: '1', title: 'Dune', libraryId: 'lib-central'),
      makeRental(
        id: '2',
        title: '1984',
        libraryId: 'lib-central',
        returnedDate: DateTime(2026, 12, 10),
        status: 'returned',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: HistoryPage(
          userId: 'user-1',
          rentalsStream: Stream.value(rentals),
          libraryNameLoader: (libraryId) async {
            loadCount++;
            return libraryId == 'lib-central' ? 'Central Library' : 'Other';
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dune'), findsOneWidget);
    expect(find.text('1984'), findsOneWidget);
    expect(find.text('Borrowed from: Central Library'), findsNWidgets(2));
    expect(loadCount, 1);
  });

  testWidgets('falls back to Unknown library when lookup fails', (
    tester,
  ) async {
    final rentals = [
      makeRental(id: '1', title: 'Foundation', libraryId: 'lib-missing'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: HistoryPage(
          userId: 'user-1',
          rentalsStream: Stream.value(rentals),
          libraryNameLoader: (_) => Future.error(Exception('network error')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Borrowed from: Unknown library'), findsOneWidget);
  });

  testWidgets('omits library line for legacy rentals without libraryId', (
    tester,
  ) async {
    final rentals = [
      makeRental(id: '1', title: 'The Hobbit', libraryId: null),
      makeRental(id: '2', title: 'Fahrenheit 451', libraryId: '   '),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: HistoryPage(
          userId: 'user-1',
          rentalsStream: Stream.value(rentals),
          libraryNameLoader: (_) async => 'Should Not Be Called',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('The Hobbit'), findsOneWidget);
    expect(find.text('Fahrenheit 451'), findsOneWidget);
    expect(find.textContaining('Borrowed from:'), findsNothing);
  });
}
