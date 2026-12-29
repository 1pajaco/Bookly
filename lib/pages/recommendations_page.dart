import 'package:flutter/material.dart';

import '../models/rental.dart';
import '../services/book_service.dart';
import '../services/recommendation_service.dart';
import '../services/rental_service.dart';
import '../widgets/book_cover.dart';
import '../widgets/responsive_shell.dart';
import 'book_overview_page.dart';

class RecommendationsPage extends StatefulWidget {
  const RecommendationsPage({
    super.key,
    required this.userId,
    this.embedded = false,
  });

  final String userId;

  /// True when shown inside ResponsiveShell, which supplies the app bar.
  final bool embedded;

  @override
  State<RecommendationsPage> createState() => _RecommendationsPageState();
}

class _RecommendationsPageState extends State<RecommendationsPage> {
  late Future<_RecommendationsResult> _future;

  @override
  void initState() {
    super.initState();
    _future = _loadRecommendations();
  }

  /// Tries the KNN list first, then the user's genres, then popular books.
  Future<_RecommendationsResult> _loadRecommendations() async {
    var failed = false;

    // A source that fails must not stop the next one from being tried.
    Future<List<T>> attempt<T>(Future<List<T>> Function() load) async {
      try {
        return await load();
      } catch (e) {
        print('Error loading recommendations: $e');
        failed = true;
        return [];
      }
    }

    final rentals = await attempt(
      () => RentalService.fetchUserRentalHistory(widget.userId, limit: 50),
    );
    final rentedBookIds = {for (final rental in rentals) rental.bookId};

    final sources = <String, Future<List<Map<String, dynamic>>> Function()>{
      'Liked by readers with similar taste': () async =>
          BookService.getBooksByIds(
            await RecommendationService.forUser(widget.userId),
          ),
      'Based on the genres you rent': () => _booksFromRentedGenres(rentals),
      'Popular with readers': () async =>
          BookService.getBooksByIds(await RecommendationService.popular()),
    };

    for (final MapEntry(key: reason, value: load) in sources.entries) {
      final books = (await attempt(load))
          .where(
            (book) =>
                book['retired'] != true && !rentedBookIds.contains(book['id']),
          )
          .take(15)
          .toList();
      if (books.isNotEmpty) {
        return _RecommendationsResult(books: books, reason: reason);
      }
    }

    return _RecommendationsResult(
      message: failed
          ? 'Could not load recommendations. Check your connection.'
          : 'No recommendations yet. Rate a few books to get some.',
    );
  }

  /// A random mix from the three genres the user rents most.
  Future<List<Map<String, dynamic>>> _booksFromRentedGenres(
    List<Rental> rentals,
  ) async {
    final genreCounts = <String, int>{};
    for (final rental in rentals) {
      final book = await BookService.getBook(rental.bookId);
      final genre = (book?['genre'] as String?)?.trim();
      if (genre != null && genre.isNotEmpty) {
        genreCounts[genre] = (genreCounts[genre] ?? 0) + 1;
      }
    }

    final topGenres = genreCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final books = <Map<String, dynamic>>[];
    for (final genre in topGenres.take(3)) {
      books.addAll(await BookService.getBooksByGenre(genre.key, limit: 25));
    }
    return books..shuffle();
  }

  Future<void> _refresh() async {
    setState(() {
      _future = _loadRecommendations();
    });
    await _future;
  }

  @override
  Widget build(BuildContext context) {
    final body = ResponsiveFormContainer(
      maxWidth: 760,
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<_RecommendationsResult>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }

            final result = snapshot.data;
            if (result == null) {
              return const Center(child: Text('Loading recommendations...'));
            }

            if (result.books == null || result.books!.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(result.message ?? 'No recommendations yet.'),
                ),
              );
            }

            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: result.books!.length + 1,
              separatorBuilder: (context, index) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Text(
                    result.reason ?? '',
                    style: Theme.of(context).textTheme.titleMedium,
                  );
                }
                final book = result.books![index - 1];
                final title = (book['title'] ?? '') as String;
                final author = (book['author'] ?? '') as String;
                final genre = (book['genre'] ?? '') as String;
                final cover = (book['coverUrl'] ?? '') as String;

                return Card(
                  child: ListTile(
                    leading: _Cover(url: cover),
                    title: Text(title.isNotEmpty ? title : 'Untitled'),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (author.isNotEmpty) Text(author),
                        if (genre.isNotEmpty) Text('Genre: $genre'),
                      ],
                    ),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) =>
                              BookOverviewPage(bookData: book),
                        ),
                      );
                    },
                  ),
                );
              },
            );
          },
        ),
      ),
    );

    if (widget.embedded) return body;

    return Scaffold(
      appBar: AppBar(title: const Text('Recommended for You')),
      body: body,
    );
  }
}

class _RecommendationsResult {
  const _RecommendationsResult({this.books, this.message, this.reason});

  final List<Map<String, dynamic>>? books;
  final String? message;

  /// Why these books, shown above the list.
  final String? reason;
}

class _Cover extends StatelessWidget {
  const _Cover({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 52,
      height: 72,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: BookCover(url: url, iconSize: 32),
      ),
    );
  }
}
