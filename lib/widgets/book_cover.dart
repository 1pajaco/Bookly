import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

/// A book cover that fills its parent and falls back to an icon.
///
/// Give it a bounded parent (SizedBox, Expanded, AspectRatio).
class BookCover extends StatelessWidget {
  const BookCover({
    super.key,
    required this.url,
    this.iconSize = 50,
    this.offlineCache = false,
  });

  final String? url;
  final double iconSize;

  /// Keep a copy on disk so the cover still shows offline (mobile only).
  final bool offlineCache;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(Icons.book, size: iconSize, color: scheme.onSurfaceVariant),
      ),
    );

    var source = url?.trim() ?? '';
    if (source.isEmpty) return SizedBox.expand(child: fallback);

    if (kIsWeb) {
      // Google Books returns http:// thumbnails, which an https page blocks.
      if (source.startsWith('http://')) {
        source = 'https://${source.substring(7)}';
      }
      return SizedBox.expand(
        child: Image.network(
          source,
          fit: BoxFit.cover,
          // Uses a plain <img> element when the image host sends no CORS
          // headers.
          webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
          errorBuilder: (context, error, stackTrace) => fallback,
        ),
      );
    }

    return SizedBox.expand(
      child: offlineCache
          ? CachedNetworkImage(
              imageUrl: source,
              fit: BoxFit.cover,
              placeholder: (context, url) => const Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              errorWidget: (context, url, error) => fallback,
            )
          : Image.network(
              source,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => fallback,
            ),
    );
  }
}
