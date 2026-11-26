/// Episode order for the TV player's Previous / Next buttons: seasons in the
/// order the details page lists them, episodes as the provider lists them.
List<T> flattenSeasons<T>(
  Map<String, List<T>>? episodesBySeason,
  List<String> seasonKeys,
) {
  if (episodesBySeason == null) return const [];
  return [for (final key in seasonKeys) ...?episodesBySeason[key]];
}

/// The item [delta] places away from the current one, or null at either end
/// (no wrap-around: "Next" on the last episode does nothing).
T? adjacentItem<T>(List<T> items, bool Function(T item) isCurrent, int delta) {
  final index = items.indexWhere(isCurrent);
  if (index < 0) return null;
  final target = index + delta;
  if (target < 0 || target >= items.length) return null;
  return items[target];
}
