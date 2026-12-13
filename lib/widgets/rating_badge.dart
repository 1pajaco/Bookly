import 'package:flutter/material.dart';

/// Matches the average of the mock reviews in review_section.dart.
const double kMockAverageRating = 4.5;

/// The book's average rating. Reads `ratingAvg` from the book document
/// (per docs/DATA_MODEL.md) once populated, and shows mock data until then.
double ratingFor(Map<String, dynamic> book) =>
    (book['ratingAvg'] as num?)?.toDouble() ?? kMockAverageRating;

class RatingBadge extends StatelessWidget {
  const RatingBadge({super.key, required this.rating});

  final double rating;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final value = rating.toStringAsFixed(1);

    return Semantics(
      label: 'Rated $value out of 5',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: scheme.surface.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(width: 2),
            const Icon(Icons.star, size: 13, color: Colors.amber),
          ],
        ),
      ),
    );
  }
}