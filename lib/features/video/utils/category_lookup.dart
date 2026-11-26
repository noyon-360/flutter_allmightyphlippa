import 'package:get/get.dart';

import '../../genre/controllers/genre_controller.dart';

/// Category name for a title's category id, from the category list already
/// loaded for that section (`movies`, `series` or `channels`). Sent with
/// history / favourite updates so favourites, history and search can show a
/// category badge (client, Android TV V1 #7). Null when unknown.
String? categoryNameFor(String genreTag, String? categoryId) {
  if (categoryId == null || categoryId.isEmpty) return null;
  if (!Get.isRegistered<GenreController>(tag: genreTag)) return null;
  return Get.find<GenreController>(tag: genreTag).genres
      .firstWhereOrNull((g) => g.categoryId == categoryId)
      ?.categoryName;
}
