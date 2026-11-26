import 'package:flutter/material.dart';

import '../../config/app_palette.dart';
import 'tv_focus_wrapper.dart';

/// 2:3 poster tile for the TV grids (Movies, Series): artwork, title and a
/// second line for the category (client: show which category a title
/// belongs to), with the rating on the artwork.
class TvPosterCard extends StatelessWidget {
  final String title;
  final String imageUrl;
  final String? subtitle;
  final String? rating;
  final IconData placeholderIcon;
  final VoidCallback onTap;

  const TvPosterCard({
    super.key,
    required this.title,
    required this.imageUrl,
    required this.onTap,
    this.subtitle,
    this.rating,
    this.placeholderIcon = Icons.movie,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TvFocusWrapper(
      onTap: onTap,
      borderRadius: 10,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(
                      color: palette.surface,
                      child: imageUrl.isEmpty
                          ? Icon(placeholderIcon, color: palette.textSecondary)
                          : Image.network(
                              imageUrl,
                              fit: BoxFit.cover,
                              // Posters are shown ~150 px wide; decoding the
                              // provider's full-size artwork for every tile
                              // costs memory low-end TV boxes don't have.
                              cacheWidth: 300,
                              errorBuilder: (_, _, _) => Icon(
                                placeholderIcon,
                                color: palette.textSecondary,
                              ),
                            ),
                    ),
                    if (rating != null)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            rating!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.textSecondary, fontSize: 11),
              ),
          ],
        ),
      ),
    );
  }
}
