import 'package:flutter_almightyflippa/core/services/parental_lock_service.dart';
import 'package:flutx_core/flutx_core.dart';
import 'package:get/get.dart';

import '../../genre/controllers/genre_controller.dart';
import '../../genre/repo/genre_repo.dart';
import '../../playlist/models/server_request_model.dart';
import '../models/movie_response_model.dart';
import '../models/single_movie_response_model.dart';
import '../repositories/movie_repo.dart';
import '../../../core/api/network_result.dart';

class MovieController extends GetxController {
  final _movieRepo = Get.find<MovieRepo>();

  final movies = <MoviesResponseModel>[].obs;
  final movie = Rxn<SingleMovieResponseModel>();

  final isLoading = false.obs;
  final isMoreLoading = false.obs;
  final hasMore = true.obs;
  final errorMessage = Rxn<String>();
  final selectedCategoryId = ''.obs;
  int _currentPage = 1;
  final int _limit = 10;

  @override
  void onInit() {
    super.onInit();
    getMovies();
    Get.put(GenreController(), tag: 'movies').getGenres(type: ServerType.movies);
    if (Get.isRegistered<ParentalLockService>()) {
      ever(ParentalLockService.to.changes, (_) => _applyParentalLock());
    }
  }

  bool _hidden(MoviesResponseModel m) =>
      ParentalLockService.hides(ParentalSection.movies, m.categoryId);

  /// Applies lock changes right away: leave a category that just got
  /// locked, drop newly locked items, or reload when something was unlocked
  /// (filtered-out items can't be brought back without fetching them again).
  void _applyParentalLock() {
    // A load in flight would drop the reload/switch below (it returns early
    // while loading), so apply the change once it has finished.
    if (isLoading.value) {
      once(isLoading, (_) => _applyParentalLock());
      return;
    }
    final lock = ParentalLockService.to;
    if (lock.isHidden(ParentalSection.movies, selectedCategoryId.value)) {
      getMovies(categoryId: '');
    } else if (lock.lastChangeReveals) {
      getMovies(categoryId: selectedCategoryId.value);
    } else {
      movies.removeWhere(_hidden);
    }
  }


  Future<void> getMovies({bool isLoadMore = false, String? categoryId}) async {
    if (isLoading.value || isMoreLoading.value) return;
    if (isLoadMore && !hasMore.value) return;

    if (categoryId != null) {
      selectedCategoryId.value = categoryId;
    }

    if (isLoadMore) {
      isMoreLoading.value = true;
    } else {
      isLoading.value = true;
      errorMessage.value = null;
      _currentPage = 1;
      hasMore.value = true;
    }



    final result = await (selectedCategoryId.value.isNotEmpty
        ? Get.find<GenreRepo>().getGenresById<MoviesResponseModel>(
            id: selectedCategoryId.value,
            type: ServerType.movies,
            page: _currentPage,
            limit: _limit,
          )
        : _movieRepo.getMovies(
            page: _currentPage,
            limit: _limit,
          ));

    result.fold(
      (fail) {
        DPrint.error('Error fetching movies: ${fail.message}');
        errorMessage.value = fail.message;
      },
      (success) {
        errorMessage.value = null;
        if (success.data.length < _limit) {
          hasMore.value = false;
        }
        final data = success.data.where((m) => !_hidden(m)).toList();

        if (isLoadMore) {
          // Xtream's catalog ordering isn't guaranteed stable across
          // separate paginated requests, so a later page can return an
          // item already present from an earlier one. Drop repeats instead
          // of rendering the same movie twice in the list.
          final existingIds = movies.map((m) => m.streamId).toSet();
          movies.addAll(data.where((m) => !existingIds.contains(m.streamId)));
        } else {
          movies.assignAll(data);
        }
        _currentPage++;
      },
    );

    if (isLoadMore) {
      isMoreLoading.value = false;
    } else {
      isLoading.value = false;
    }
  }

  /// Details have their own flag, so the Movies grid behind the details
  /// page keeps its posters (and the remote's place) instead of showing a
  /// spinner.
  final isDetailLoading = false.obs;

  Future<void> getMovieDetails({required int streamId}) async {
    isDetailLoading.value = true;
    final result = await _movieRepo.getMovieDetails(streamId: streamId);

    isDetailLoading.value = false;

    result.fold(
      (fail) {
        DPrint.error(
          '❌ ERROR: Fetching movie details failed for streamId: $streamId',
        );
        DPrint.error('   Message: ${fail.message}');
        DPrint.error('   Status Code: ${fail.statusCode}');
      },
      (success) {
        DPrint.info('Movie details fetched successfully');
        final data = success.data;

        movie.value = data;
      },
    );
  }
}
