import 'package:flutter_almightyflippa/core/utils/tv_device.dart';
import 'package:flutter/material.dart';
import 'package:flutter_almightyflippa/core/common/widgets/tv_focus_wrapper.dart';
import 'package:get/get.dart';
import '../../../core/constants/app_colors.dart';
import '../../history/utils/open_watch_history_item.dart';
import '../controllers/favourite_controller.dart';
import 'package:flutter_almightyflippa/core/config/app_palette.dart';

class FavouriteScreen extends StatefulWidget {
  const FavouriteScreen({super.key});

  @override
  State<FavouriteScreen> createState() => _FavouriteScreenState();
}

class _FavouriteScreenState extends State<FavouriteScreen> {
  final controller = Get.put(FavouriteController());
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      controller.getFavourites(isLoadMore: true);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.palette.background,
      appBar: AppBar(
        elevation: 0,
        // TV: the remote's Back does this (client: no on-screen back).
        automaticallyImplyLeading: !TvDevice.isTv,
        leading: TvDevice.isTv ? null : BackButton(),
        title: Text(
          'Favourites',
          style: TextStyle(
            color: context.palette.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: Obx(() {
        final screenWidth = MediaQuery.of(context).size.width;
        int crossAxisCount = 2;
        if (screenWidth >= 900) {
          crossAxisCount = 4;
        } else if (screenWidth >= 600) {
          crossAxisCount = 3;
        }

        if (controller.isLoading.value) {
          return const Center(
            child: CircularProgressIndicator(color: AppColors.red),
          );
        }

        if (controller.favourites.isEmpty) {
          return Center(
            child: Text(
              'No favourites yet',
              style: TextStyle(color: context.palette.textSecondary),
            ),
          );
        }

        return Column(
          children: [
            Expanded(
              child: GridView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.all(16),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  childAspectRatio: 1.5,
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 16,
                ),
                itemCount: controller.favourites.length,
                itemBuilder: (context, index) {
                  final item = controller.favourites[index];
                  final card = TvFocusWrapper(
                    // Same opener as History: live channels open the live
                    // player. Before, anything not a movie opened as a series,
                    // so a favourite channel couldn't be played.
                    onTap: () => openWatchHistoryItem(item),
                    child: Stack(
                      children: [
                        // Thumbnail
                        Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            image: DecorationImage(
                              image: NetworkImage(item.thumbnail),
                              fit: BoxFit.cover,
                              onError: (_, __) {},
                            ),
                          ),
                        ),
                        // Overlay Gradient
                        Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.black.withOpacity(0.8),
                              ],
                            ),
                          ),
                        ),
                        // Text and Action
                        Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.name ?? 'Unknown Title',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      item.videoType.capitalizeFirst ?? '',
                                      style: TextStyle(
                                        color: AppColors.primaryGray,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              // TV: the remove button sits beside the card
                              // (below); inside it a remote can't reach it.
                              if (!TvDevice.isTv)
                              IconButton(
                                icon: const Icon(
                                  Icons.delete_outline,
                                  color: Colors.white,
                                  size: 20,
                                ),
                                onPressed: () =>
                                    controller.removeFavourite(item),
                                constraints: const BoxConstraints(),
                                padding: EdgeInsets.zero,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                  if (!TvDevice.isTv) return card;
                  return Row(
                    children: [
                      Expanded(child: card),
                      const SizedBox(width: 6),
                      TvFocusWrapper(
                        onTap: () => controller.removeFavourite(item),
                        borderRadius: 20,
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(
                            Icons.delete_outline,
                            color: Colors.white,
                            size: 22,
                            semanticLabel: 'Remove from favourites',
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            if (controller.isMoreLoading.value)
              const Padding(
                padding: EdgeInsets.all(16.0),
                child: CircularProgressIndicator(color: AppColors.red),
              ),
          ],
        );
      }),
    );
  }
}
