import 'package:flutter/material.dart';
import '../auth.dart';
import '../services/rental_service.dart';
import '../services/review_service.dart';
import '../services/library_service.dart';
import '../services/librarian_service.dart';
import '../widgets/book_cover.dart';
import '../widgets/rating_badge.dart';
import '../widgets/responsive_shell.dart';
import '../widgets/review_section.dart';
import 'book_admin_page.dart';

class BookOverviewPage extends StatefulWidget {
  final Map<String, dynamic> bookData;

  const BookOverviewPage({super.key, required this.bookData});

  @override
  State<BookOverviewPage> createState() => _BookOverviewPageState();
}

class _BookOverviewPageState extends State<BookOverviewPage> {
  bool _isRenting = false;
  bool _isRented = false;
  bool _stockLoading = true;
  bool _stockFailed = false;
  List<Map<String, dynamic>> _librariesWithStock = [];
  List<Map<String, dynamic>> _librariesHolding = [];
  bool _isLibrarian = false;

  List<ReviewItemMock>? _reviews;
  bool _reviewsLoading = true;
  bool _reviewsFailed = false;

  // Keeps posted reviews and typed text when the layout changes on resize.
  final GlobalKey _reviewsKey = GlobalKey();

  String get _bookId => (widget.bookData['id'] ?? '') as String;

  @override
  void initState() {
    super.initState();
    _checkLibrarian();
    _checkIfAlreadyRented();
    _loadStock();
    _loadReviews();
  }

  Future<void> _loadReviews() async {
    try {
      final reviews = await ReviewService.getReviewsForBook(_bookId);
      if (!mounted) return;
      setState(() {
        _reviews = reviews.map(ReviewItemMock.fromReview).toList();
        _reviewsLoading = false;
        _reviewsFailed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _reviews = [];
        _reviewsLoading = false;
        _reviewsFailed = true;
      });
    }
  }

  Future<void> _checkLibrarian() async {
    final user = Auth().currentUser;
    if (user == null) return;
    final isLib = await LibrarianService.isLibrarianByUid(user.uid);
    if (mounted) {
      setState(() => _isLibrarian = isLib);
    }
  }

  Future<void> _checkIfAlreadyRented() async {
    final user = Auth().currentUser;
    if (user != null) {
      final hasRented = await RentalService.hasUserRentedBook(
        user.uid,
        _bookId,
      );
      if (mounted) {
        setState(() => _isRented = hasRented);
      }
    }
  }

  Future<void> _loadStock() async {
    try {
      final withStock = await LibraryService.getLibrariesWithStock(_bookId);
      final holding = await LibraryService.getLibrariesHoldingBook(_bookId);
      if (!mounted) return;
      setState(() {
        _librariesWithStock = withStock;
        _librariesHolding = holding;
        _stockLoading = false;
        _stockFailed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _stockLoading = false;
        _stockFailed = true;
      });
    }
  }

  Future<void> _rentBook() async {
    final user = Auth().currentUser;
    if (user == null) return;

    setState(() => _isRenting = true);

    final bookTitle = widget.bookData['title'] ?? 'Unknown Book';
    final bookCoverUrl = widget.bookData['coverUrl'] ?? '';

    // Always prompt selection, even if only one library
    final selectedLibraryId = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final list = _librariesWithStock.isNotEmpty
            ? _librariesWithStock
            : _librariesHolding;
        return AlertDialog(
          title: const Text('Select Library'),
          content: SizedBox(
            width: 420,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: list.length,
              itemBuilder: (context, index) {
                final lib = list[index];
                return ListTile(
                  title: Text(lib['name'] as String),
                  subtitle: Text(
                    lib.containsKey('totalCount')
                        ? 'Available: ${lib['availableCount']} • Rented: ${(lib['totalCount'] as int) - (lib['availableCount'] as int)}'
                        : 'Available copies: ${lib['availableCount']}',
                  ),
                  onTap: () => Navigator.pop(ctx, lib['libraryId'] as String),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );

    if (!mounted) return;

    // Cancelled: not a failure.
    if (selectedLibraryId == null) {
      setState(() => _isRenting = false);
      return;
    }

    // If selected library has no available copies, inform the user
    final selected = _librariesWithStock.firstWhere(
      (e) => e['libraryId'] == selectedLibraryId,
      orElse: () => {'availableCount': 0},
    );
    if (((selected['availableCount'] as int?) ?? 0) == 0) {
      setState(() => _isRenting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No copies available in selected library'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final rentalId = await RentalService.rentBookFromLibrary(
      userId: user.uid,
      bookId: _bookId,
      bookTitle: bookTitle,
      bookCoverUrl: bookCoverUrl,
      libraryId: selectedLibraryId,
    );

    if (!mounted) return;

    setState(() {
      _isRenting = false;
      if (rentalId != null) _isRented = true;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          rentalId != null
              ? 'Rental successful!'
              : 'Failed to rent book. Please try again.',
        ),
        backgroundColor: rentalId != null ? Colors.green : Colors.red,
        duration: const Duration(seconds: 2),
      ),
    );
    if (rentalId != null) _loadStock();
  }

  Future<void> _submitReview(int rating, String comment) async {
    final user = Auth().currentUser;
    if (user == null) {
      throw StateError('You must be signed in to post a review.');
    }
    await ReviewService.saveReview(
      userId: user.uid,
      bookId: _bookId,
      rating: rating,
      text: comment,
      userDisplayName: user.email?.split('@').first ?? 'Reader',
    );
  }

  // TODO(backend): create or delete reviews/{reviewId}/likes/{uid}.
  Future<void> _toggleLike(String reviewId, bool liked) async {}

  @override
  Widget build(BuildContext context) {
    final isDesktop = ResponsiveBreakpoints.isDesktop(context);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(isDesktop ? 24 : 16),
        child: isDesktop ? _buildDesktop() : _buildMobile(),
      ),
    );
  }

  Widget _buildDesktop() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1150),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 280,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _cover(280, 420),
                  const SizedBox(height: 16),
                  _buildStockSummary(),
                  const SizedBox(height: 16),
                  _buildActionButton(),
                ],
              ),
            ),
            const SizedBox(width: 32),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeading(large: true),
                  const SizedBox(height: 16),
                  _buildChips(),
                  const SizedBox(height: 24),
                  _buildSynopsis(),
                  const SizedBox(height: 24),
                  _buildReviews(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobile() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cover(140, 210),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeading(large: false),
                  const SizedBox(height: 12),
                  _buildChips(),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        _buildSynopsis(),
        const SizedBox(height: 24),
        _buildActionButton(),
        const SizedBox(height: 24),
        _buildReviews(),
      ],
    );
  }

  Widget _cover(double width, double height) {
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: BookCover(url: widget.bookData['coverUrl'] as String?),
      ),
    );
  }

  Widget _buildHeading({required bool large}) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.bookData['title'] ?? 'No title',
          style:
              (large
                      ? theme.textTheme.headlineMedium
                      : theme.textTheme.titleLarge)
                  ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          'by ${widget.bookData['author'] ?? 'Unknown author'}',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (ratingFor(widget.bookData) case final rating?) ...[
          const SizedBox(height: 8),
          RatingBadge(rating: rating),
        ],
      ],
    );
  }

  Widget _buildChips() {
    String value(String key) => (widget.bookData[key] ?? '').toString().trim();
    final genre = value('genre');
    final published = value('publishedDate');
    final pages = value('pageCount');

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (genre.isNotEmpty) Chip(label: Text(genre)),
        if (published.isNotEmpty) Chip(label: Text('Published $published')),
        if (pages.isNotEmpty) Chip(label: Text('$pages pages')),
      ],
    );
  }

  Widget _buildSynopsis() {
    final theme = Theme.of(context);
    final description = (widget.bookData['description'] ?? '').toString();

    return Card(
      margin: EdgeInsets.zero,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Book Synopsis',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(
              description.isEmpty ? 'No description available' : description,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStockSummary() {
    final Widget content;
    if (_stockLoading) {
      content = const LinearProgressIndicator();
    } else if (_stockFailed) {
      content = const Text('Could not load stock. Check your connection.');
    } else if (_librariesHolding.isEmpty) {
      content = const Text('No library holds this book yet.');
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final lib in _librariesHolding)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${lib['name']}: ${lib['availableCount']} of '
                '${lib['totalCount']} available',
              ),
            ),
        ],
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Availability',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            content,
          ],
        ),
      ),
    );
  }

  Widget _buildActionButton() {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
    );

    final String label;
    if (_isRented) {
      label = 'Rented';
    } else if (_stockLoading) {
      label = 'Checking stock...';
    } else if (_librariesWithStock.isEmpty) {
      label = 'None in stock';
    } else {
      label = 'Rent';
    }

    return SizedBox(
      width: double.infinity,
      height: 50,
      child: _isLibrarian
          ? ElevatedButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) =>
                        BookAdminPage(initialBookData: widget.bookData),
                  ),
                );
              },
              icon: const Icon(Icons.edit),
              label: const Text('Add / Edit Book'),
              style: ElevatedButton.styleFrom(shape: shape),
            )
          : ElevatedButton(
              onPressed:
                  (_isRenting ||
                      _isRented ||
                      _stockLoading ||
                      _stockFailed ||
                      Auth().currentUser == null)
                  ? null
                  : _rentBook,
              style: ElevatedButton.styleFrom(shape: shape),
              child: _isRenting
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(label, style: const TextStyle(fontSize: 16)),
            ),
    );
  }

  Widget _buildReviews() {
    if (_reviewsLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final user = Auth().currentUser;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_reviewsFailed)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'Could not load reviews. Check your connection.',
              style: TextStyle(color: Colors.orange),
            ),
          ),
        ReviewSection(
          key: _reviewsKey,
          bookId: _bookId,
          reviews: _reviews ?? const [],
          canReview: user != null,
          canLike: user != null,
          currentUserId: user?.uid,
          currentUsername: user?.email?.split('@').first ?? 'Reader',
          onSubmitReview: _submitReview,
          onToggleLike: _toggleLike,
        ),
      ],
    );
  }
}