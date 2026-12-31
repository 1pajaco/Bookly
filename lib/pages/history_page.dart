import 'package:flutter/material.dart';

import '../models/rental.dart';
import '../services/library_service.dart';
import '../services/rental_service.dart';
import '../widgets/book_cover.dart';
import '../widgets/responsive_shell.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({
    super.key,
    required this.userId,
    this.embedded = false,
    this.rentalsStream,
    this.libraryNameLoader,
  });

  final String userId;

  /// True when shown inside ResponsiveShell, which supplies the app bar.
  final bool embedded;

  /// Optional override for testing or custom rental streams.
  final Stream<List<Rental>>? rentalsStream;

  /// Optional override for resolving library IDs to display names.
  final Future<String> Function(String libraryId)? libraryNameLoader;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  late Stream<List<Rental>> _rentals;
  final Map<String, Future<String>> _libraryNames = {};

  @override
  void initState() {
    super.initState();
    _rentals = _createRentalsStream();
  }

  @override
  void didUpdateWidget(HistoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userId != oldWidget.userId ||
        widget.rentalsStream != oldWidget.rentalsStream) {
      _rentals = _createRentalsStream();
    }
    if (widget.libraryNameLoader != oldWidget.libraryNameLoader) {
      _libraryNames.clear();
    }
  }

  Stream<List<Rental>> _createRentalsStream() {
    return widget.rentalsStream ??
        RentalService.getUserRentalHistory(widget.userId);
  }

  Future<String> _libraryName(String libraryId) {
    final loader = widget.libraryNameLoader ?? LibraryService.getLibraryName;
    return _libraryNames.putIfAbsent(libraryId, () => loader(libraryId));
  }

  @override
  Widget build(BuildContext context) {
    final body = ResponsiveFormContainer(
      maxWidth: 760,
      child: StreamBuilder<List<Rental>>(
        stream: _rentals,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text('Error loading history: ${snapshot.error}'),
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final rentals = snapshot.data ?? [];
          if (rentals.isEmpty) {
            return const Center(child: Text('No rental history yet.'));
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: rentals.length,
            separatorBuilder: (context, index) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final rental = rentals[index];
              final libraryId = rental.libraryId?.trim();
              return Card(
                child: ListTile(
                  leading: _CoverImage(url: rental.bookCoverUrl),
                  title: Text(
                    rental.bookTitle.isNotEmpty
                        ? rental.bookTitle
                        : 'Untitled book',
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (libraryId != null && libraryId.isNotEmpty)
                          _borrowedFromLibrary(libraryId),
                        Text('Rented: ${_formatDate(rental.rentalDate)}'),
                        Text('Due: ${_formatDate(rental.dueDate)}'),
                        if (rental.returnedDate != null)
                          Text(
                            'Returned: ${_formatDate(rental.returnedDate!)}',
                          ),
                      ],
                    ),
                  ),
                  trailing: _StatusChip(status: rental.status),
                ),
              );
            },
          );
        },
      ),
    );

    if (widget.embedded) return body;

    return Scaffold(
      appBar: AppBar(title: const Text('Rental History')),
      body: body,
    );
  }

  Widget _borrowedFromLibrary(String libraryId) {
    return FutureBuilder<String>(
      future: _libraryName(libraryId),
      builder: (context, snap) => Text(
        snap.hasData
            ? 'Borrowed from: ${snap.data}'
            : (snap.hasError
                  ? 'Borrowed from: Unknown library'
                  : 'Borrowed from: loading...'),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${twoDigits(local.month)}-${twoDigits(local.day)}';
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final normalized = status.trim().toLowerCase();
    final color = switch (normalized) {
      'returned' => Colors.green.shade100,
      'active' => Colors.blue.shade100,
      _ => Colors.grey.shade300,
    };
    final textColor = switch (normalized) {
      'returned' => Colors.green.shade900,
      'active' => Colors.blue.shade900,
      _ => Colors.grey.shade800,
    };
    final label = normalized.isNotEmpty
        ? normalized[0].toUpperCase() + normalized.substring(1)
        : 'Unknown';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _CoverImage extends StatelessWidget {
  const _CoverImage({required this.url});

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
