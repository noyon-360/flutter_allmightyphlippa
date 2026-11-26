import 'package:flutter/material.dart';

/// The 12 preset avatars (`avatar_01`…`avatar_12`, the backend's list).
/// Drawn in code (colour + icon) rather than images, so every app (Android,
/// iOS, Apple TV) can draw the same set without shipping artwork. The Apple
/// TV app uses the same colours.
class AvatarPreset {
  final Color color;
  final IconData icon;
  const AvatarPreset(this.color, this.icon);
}

const Map<String, AvatarPreset> avatarPresets = {
  'avatar_01': AvatarPreset(Color(0xFFFBB41E), Icons.face), // LABBY yellow
  'avatar_02': AvatarPreset(Color(0xFFE53935), Icons.face_2),
  'avatar_03': AvatarPreset(Color(0xFF1E88E5), Icons.face_3),
  'avatar_04': AvatarPreset(Color(0xFF43A047), Icons.face_4),
  'avatar_05': AvatarPreset(Color(0xFF8E24AA), Icons.face_5),
  'avatar_06': AvatarPreset(Color(0xFFFB8C00), Icons.face_6),
  'avatar_07': AvatarPreset(Color(0xFF00897B), Icons.pets),
  'avatar_08': AvatarPreset(Color(0xFFD81B60), Icons.star),
  'avatar_09': AvatarPreset(Color(0xFF3949AB), Icons.rocket_launch),
  'avatar_10': AvatarPreset(Color(0xFF6D4C41), Icons.sports_esports),
  'avatar_11': AvatarPreset(Color(0xFF00ACC1), Icons.music_note),
  'avatar_12': AvatarPreset(Color(0xFF546E7A), Icons.sports_soccer),
};

const List<String> avatarKeys = [
  'avatar_01', 'avatar_02', 'avatar_03', 'avatar_04', 'avatar_05', 'avatar_06',
  'avatar_07', 'avatar_08', 'avatar_09', 'avatar_10', 'avatar_11', 'avatar_12',
];

class ProfileAvatar extends StatelessWidget {
  final String avatar;
  final double size;

  const ProfileAvatar({super.key, required this.avatar, this.size = 96});

  @override
  Widget build(BuildContext context) {
    final preset = avatarPresets[avatar] ?? avatarPresets['avatar_01']!;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: preset.color,
        borderRadius: BorderRadius.circular(size * 0.18),
      ),
      child: Icon(preset.icon, color: Colors.white, size: size * 0.6),
    );
  }
}
