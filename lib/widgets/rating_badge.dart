import 'package:flutter/material.dart';

/// The book's average rating from `ratingAvg` (docs/DATA_MODEL.md), or null
/// when the book has none yet.
double? ratingFor(Map<String, dynamic> book) {
  final avg = (book['ratingAvg'] as num?)?.toDouble();
  // Ratings run from 1 to 5, so 0 also means "no reviews".
  return avg != null && avg > 0 ? avg : null;
}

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
