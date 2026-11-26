import 'package:flutter_almightyflippa/core/services/parental_lock_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_almightyflippa/core/constants/app_colors.dart';
import 'package:flutter_almightyflippa/core/common/widgets/tv_focus_wrapper.dart';
import 'package:flutter_almightyflippa/core/common/widgets/tv_poster_card.dart';
import 'package:flutter_almightyflippa/core/common/widgets/browse_layout_toggle.dart';
import 'package:flutter_almightyflippa/core/services/browse_layout_service.dart';
import 'package:flutter_almightyflippa/core/utils/tv_device.dart';
import 'package:get/get.dart';

import 'package:flutter_almightyflippa/features/search/widgets/search_section_widget.dart';
import '../../genre/controllers/genre_controller.dart';
import '../../genre/screens/category_selection_screen.dart';
import '../../playlist/models/server_request_model.dart';
import '../../video/screens/video_play_screen.dart';
import '../controllers/movie_controller.dart';
import 'package:flutter_almightyflippa/core/config/app_palette.dart';

class MovieScreen extends StatefulWidget {
  const MovieScreen({super.key});

  @override
  State<MovieScreen> createState() => _MovieScreenState();
}

class _MovieScreenState extends State<MovieScreen> {
  final movieCtrl = Get.put(MovieController());
  final ScrollController _scrollController = ScrollController();
  bool _showBackToTop = false;

  final genreCtrl = Get.find<GenreController>(tag: 'movies');

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    // Scroll to Top visibility
    if (_scrollController.offset >= 400 && !_showBackToTop) {
      setState(() {
        _showBackToTop = true;
      });
    } else if (_scrollController.offset < 400 && _showBackToTop) {
      setState(() {
        _showBackToTop = false;
      });
    }

    // Load more
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      movieCtrl.getMovies(isLoadMore: true);
    }
  }

  void _showAllCategories(BuildContext context) {
    Get.to(
      () => CategorySelectionScreen(
        title: 'Movie Categories',
        genreTag: 'movies',
        selectedCategoryId: movieCtrl.selectedCategoryId,
        onCategorySelected: (categoryId) async {
          if (!await ParentalLockService.to.guardCategory(
            ParentalSection.movies,
            categoryId,
          )) {
            return;
          }
          movieCtrl.getMovies(categoryId: categoryId);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (movieCtrl.isLoading.value) {
        return _buildShimmerContent();
      }

      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Column(
          children: [
            const SearchSectionWidget(type: ServerType.movies),

            Expanded(
              child: RefreshIndicator.adaptive(
                onRefresh: () async {
                  await movieCtrl.getMovies();
                },
                color: AppColors.red,
                child: CustomScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    // ),

                    // Categories Header
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Categories',
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(
                                    color: context.palette.textPrimary,
                                    fontWeight: FontWeight.bold,
                                  ),
                            ),
                            // TV: "See All" sits at the end of the chips
                            // instead, so Down from Search lands on the
                            // chips rather than this far-right link.
                            if (genreCtrl.genres.length > 8 && !TvDevice.isTv)
                              TvFocusWrapper(
                                onTap: () => _showAllCategories(context),
                                child: const Text(
                                  'See All',
                                  style: TextStyle(
                                    color: AppColors.red,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),

                    // Genres List
                    SliverToBoxAdapter(
                      child: Container(
                        // 35 for the chip + the focus ring's 2px on each side.
                        height: 39,
                        margin: const EdgeInsets.symmetric(vertical: 16),
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount:
                              (genreCtrl.genres.length > 8
                                  ? 8
                                  : genreCtrl.genres.length) +
                              1 +
                              (_tvMoreChip ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (_tvMoreChip &&
                                index ==
                                    (genreCtrl.genres.length > 8
                                        ? 9
                                        : genreCtrl.genres.length + 1)) {
                              return _moreCategoriesChip(context);
                            }
                            final isAll = index == 0;
                            final genre = isAll
                                ? null
                                : genreCtrl.genres[index - 1];
                            final categoryId = isAll ? '' : genre!.categoryId;
                            final categoryName = isAll
                                ? 'All'
                                : genre!.categoryName;

                            return Obx(() {
                              final isSelected =
                                  movieCtrl.selectedCategoryId.value ==
                                  categoryId;

                              return Padding(
                                padding: const EdgeInsets.only(right: 12),
                                child: TvFocusWrapper(
                                  onTap: () async {
                                    if (!await ParentalLockService.to
                                        .guardCategory(
                                          ParentalSection.movies,
                                          categoryId,
                                        )) {
                                      return;
                                    }
                                    movieCtrl.getMovies(categoryId: categoryId);
                                  },
                                  borderRadius: 25,
                                  focusColor: context.palette.textPrimary,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? AppColors.red
                                          : context.palette.surface,
                                      borderRadius: BorderRadius.circular(25),
                                      border: Border.all(
                                        color: isSelected
                                            ? AppColors.red
                                            : context.palette.textPrimary
                                                  .withOpacity(0.1),
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      categoryName,
                                      style: TextStyle(
                                        color: isSelected
                                            ? context.palette.textPrimary
                                            : context.palette.textSecondary,
                                        fontWeight: isSelected
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            });
                          },
                        ),
                      ),
                    ),

                    // Results Title
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16.0,
                          vertical: 8.0,
                        ),
                        child: Obx(() {
                          String title = 'All Movies';
                          if (movieCtrl.selectedCategoryId.value.isNotEmpty) {
                            final genre = genreCtrl.genres.firstWhereOrNull(
                              (g) =>
                                  g.categoryId ==
                                  movieCtrl.selectedCategoryId.value,
                            );
                            title = genre?.categoryName ?? 'Movies';
                          }

                          final heading = Text(
                            title,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(
                                  color: context.palette.textPrimary,
                                  fontWeight: FontWeight.bold,
                                ),
                          );
                          if (!TvDevice.isTv) return heading;
                          return Row(
                            children: [
                              Expanded(child: heading),
                              const BrowseLayoutToggle(),
                            ],
                          );
                        }),
                      ),
                    ),

                    // Movie List
                    if (movieCtrl.movies.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: _buildMoviesEmptyOrError(),
                      )
                    else if (TvDevice.isTv && BrowseLayoutService.to.grid.value)
                      _buildTvGrid()
                    else
                      SliverList(
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final movie = movieCtrl.movies[index];
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16.0,
                              vertical: 8.0,
                            ),
                            child: TvFocusWrapper(
                              onTap: () {
                                Get.to(
                                  () => VideoPlayScreen(
                                    streamId: movie.streamId,
                                    type: ServerType.movies,
                                  ),
                                );
                              },
                              child: Row(
                                children: [
                                  Container(
                                    width: 100,
                                    height: 80,
                                    decoration: BoxDecoration(
                                      color: context.palette.surface,
                                      borderRadius: BorderRadius.circular(8),
                                      image: movie.streamIcon.isNotEmpty
                                          ? DecorationImage(
                                              image: NetworkImage(
                                                movie.streamIcon,
                                              ),
                                              fit: BoxFit.cover,
                                              onError: (_, __) {},
                                            )
                                          : null,
                                    ),
                                    child: movie.streamIcon.isEmpty
                                        ? Icon(
                                            Icons.movie,
                                            color: context.palette.textPrimary,
                                          )
                                        : null,
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          movie.name,
                                          style: TextStyle(
                                            color: context.palette.textPrimary,
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          'Movie${movie.rating.isNotEmpty && movie.rating != '0' ? ' | ⭐ ${movie.rating}' : ''}',
                                          style: TextStyle(
                                            color:
                                                context.palette.textSecondary,
                                            fontSize: 12,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }, childCount: movieCtrl.movies.length),
                      ),

                    // Loading Indicator for Pagination
                    if (movieCtrl.isMoreLoading.value)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(16.0),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: AppColors.red,
                            ),
                          ),
                        ),
                      ),

                    SliverPadding(
                      // Bottom: clear of the floating nav bar.
                      padding: EdgeInsets.only(
                        bottom: 20 + MediaQuery.of(context).padding.bottom,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        floatingActionButton: _showBackToTop
            ? FloatingActionButton(
                onPressed: () {
                  _scrollController.animateTo(
                    0,
                    duration: const Duration(milliseconds: 500),
                    curve: Curves.easeInOut,
                  );
                },
                backgroundColor: AppColors.red,
                mini: true,
                child: const Icon(Icons.arrow_upward, color: Colors.white),
              )
            : null,
      );
    });
  }

  bool get _tvMoreChip => TvDevice.isTv && genreCtrl.genres.length > 8;

  Widget _moreCategoriesChip(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: TvFocusWrapper(
        onTap: () => _showAllCategories(context),
        borderRadius: 25,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: context.palette.surface,
            borderRadius: BorderRadius.circular(25),
          ),
          alignment: Alignment.center,
          child: Text(
            'All categories…',
            style: TextStyle(color: context.palette.textPrimary, fontSize: 14),
          ),
        ),
      ),
    );
  }

  /// TV poster grid (client: grid browsing, category on each title).
  Widget _buildTvGrid() {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 150,
          childAspectRatio: 0.56,
          mainAxisSpacing: 12,
          crossAxisSpacing: 8,
        ),
        delegate: SliverChildBuilderDelegate((context, index) {
          final movie = movieCtrl.movies[index];
          final category = genreCtrl.genres
              .firstWhereOrNull((g) => g.categoryId == movie.categoryId)
              ?.categoryName;
          final rating = movie.rating.isNotEmpty && movie.rating != '0'
              ? '★ ${movie.rating}'
              : null;
          return TvPosterCard(
            title: movie.name,
            imageUrl: movie.streamIcon,
            subtitle: category ?? 'Movie',
            rating: rating,
            onTap: () => Get.to(
              () => VideoPlayScreen(
                streamId: movie.streamId,
                type: ServerType.movies,
              ),
            ),
          );
        }, childCount: movieCtrl.movies.length),
      ),
    );
  }

  Widget _buildMoviesEmptyOrError() {
    final error = movieCtrl.errorMessage.value;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32.0, vertical: 40.0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            error != null ? Icons.cloud_off : Icons.movie_outlined,
            size: 48,
            color: context.palette.textSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            error != null
                ? "Couldn't load movies.\n$error"
                : 'No movies available',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.palette.textSecondary,
              fontSize: 14,
            ),
          ),
          if (error != null) ...[
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: () => movieCtrl.getMovies(),
              icon: const Icon(Icons.refresh, color: AppColors.red),
              label: const Text(
                'Try Again',
                style: TextStyle(color: AppColors.red),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildShimmerContent() {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 50,
            decoration: BoxDecoration(
              color: context.palette.surface,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            height: 24,
            width: 100,
            decoration: BoxDecoration(
              color: context.palette.surface,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 140,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: 3,
              itemBuilder: (context, index) => Container(
                width: 160,
                margin: const EdgeInsets.only(right: 16),
                decoration: BoxDecoration(
                  color: context.palette.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Container(
            height: 24,
            width: 120,
            decoration: BoxDecoration(
              color: context.palette.surface,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView.builder(
              itemCount: 5,
              itemBuilder: (context, index) => Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Row(
                  children: [
                    Container(
                      width: 100,
                      height: 80,
                      decoration: BoxDecoration(
                        color: context.palette.surface,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 16,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: context.palette.surface,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            height: 12,
                            width: 150,
                            decoration: BoxDecoration(
                              color: context.palette.surface,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
