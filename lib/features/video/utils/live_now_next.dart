import '../../epg/models/epg_program_model.dart';

/// What's on now and next for a channel, from whatever EPG is cached.
/// Programmes may be unsorted and may have gaps.
({EpgProgramModel? current, EpgProgramModel? next}) liveNowNext(
  List<EpgProgramModel> programs,
  DateTime now,
) {
  final sorted = [...programs]
    ..sort((a, b) => a.startTime.compareTo(b.startTime));
  EpgProgramModel? current;
  for (final p in sorted) {
    if (!p.startTime.isAfter(now) && p.endTime.isAfter(now)) {
      current = p;
      break;
    }
  }
  final after = current?.endTime ?? now;
  EpgProgramModel? next;
  for (final p in sorted) {
    if (!p.startTime.isBefore(after) && p != current) {
      next = p;
      break;
    }
  }
  return (current: current, next: next);
}

/// Elapsed share of the programme, 0–1.
double liveProgress(EpgProgramModel program, DateTime now) {
  final total = program.endTime.difference(program.startTime).inSeconds;
  if (total <= 0) return 0;
  return (now.difference(program.startTime).inSeconds / total).clamp(0.0, 1.0);
}

/// SD / HD / FHD / 4K from the decoded picture height.
String? liveQualityLabel(int? height) {
  if (height == null || height <= 0) return null;
  if (height >= 2160) return '4K';
  if (height >= 1080) return 'FHD';
  if (height >= 720) return 'HD';
  return 'SD';
}
