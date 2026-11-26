/// A viewer profile ("Who's Watching") inside the account. Not the account's
/// own details (`UserEndpoints.profile`). Mirrors the backend `Profile`
/// model (`/profiles`).
class ViewerProfile {
  final String id;
  final String name;

  /// Preset key, `avatar_01`…`avatar_12` (see `ProfileAvatar`).
  final String avatar;

  /// The account's main profile: always there, can't be deleted, and used by
  /// requests that don't name a profile.
  final bool isDefault;
  final ViewerProfilePreferences preferences;

  const ViewerProfile({
    required this.id,
    required this.name,
    required this.avatar,
    required this.isDefault,
    this.preferences = const ViewerProfilePreferences(),
  });

  factory ViewerProfile.fromJson(Map<String, dynamic> json) => ViewerProfile(
    id: (json['_id'] ?? json['id'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
    avatar: (json['avatar'] ?? 'avatar_01').toString(),
    isDefault: json['isDefault'] == true,
    preferences: json['preferences'] is Map
        ? ViewerProfilePreferences.fromJson(
            Map<String, dynamic>.from(json['preferences'] as Map),
          )
        : const ViewerProfilePreferences(),
  );
}

class ViewerProfilePreferences {
  /// Language codes; empty = the stream's default.
  final String subtitleLanguage;
  final String audioLanguage;
  final bool autoplayNextEpisode;

  const ViewerProfilePreferences({
    this.subtitleLanguage = '',
    this.audioLanguage = '',
    this.autoplayNextEpisode = true,
  });

  factory ViewerProfilePreferences.fromJson(Map<String, dynamic> json) =>
      ViewerProfilePreferences(
        subtitleLanguage: (json['subtitleLanguage'] ?? '').toString(),
        audioLanguage: (json['audioLanguage'] ?? '').toString(),
        autoplayNextEpisode: json['autoplayNextEpisode'] != false,
      );
}

/// `GET /profiles` result.
class ViewerProfileList {
  final List<ViewerProfile> profiles;
  final int maxProfiles;

  const ViewerProfileList({required this.profiles, required this.maxProfiles});

  factory ViewerProfileList.fromJson(Map<String, dynamic> json) =>
      ViewerProfileList(
        profiles: ((json['profiles'] as List?) ?? const [])
            .map((e) => ViewerProfile.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        maxProfiles: (json['maxProfiles'] as num?)?.toInt() ?? 5,
      );
}
