import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../config/app_palette.dart';
import '../../services/browse_layout_service.dart';
import 'tv_focus_wrapper.dart';

/// Grid / List switch shown beside the Movies and Series titles on TV.
class BrowseLayoutToggle extends StatelessWidget {
  const BrowseLayoutToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final service = BrowseLayoutService.to;
    return Obx(() {
      final grid = service.grid.value;
      return TvFocusWrapper(
        onTap: () => service.setGrid(!grid),
        borderRadius: 20,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: context.palette.surface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                grid ? Icons.view_list : Icons.grid_view,
                size: 18,
                color: context.palette.textPrimary,
              ),
              const SizedBox(width: 6),
              Text(
                grid ? 'List view' : 'Grid view',
                style: TextStyle(
                  color: context.palette.textPrimary,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}
