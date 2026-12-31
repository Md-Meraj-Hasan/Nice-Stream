import 'dart:convert';

enum TrackSource {
  audius,
  archive,
  jamendo;

  String get label {
    switch (this) {
      case TrackSource.audius:
        return 'Audius';
      case TrackSource.archive:
        return 'Internet Archive';
      case TrackSource.jamendo:
        return 'Jamendo CC';
    }
  }

  static TrackSource fromKey(String? key) {
    switch ((key ?? '').toLowerCase()) {
      case 'archive':
        return TrackSource.archive;
      case 'jamendo':
        return TrackSource.jamendo;
      case 'audius':
      default:
        return TrackSource.audius;
    }
  }
}

enum AudioQuality {
  flac(rank: 3, badge: 'FLAC'),
  kbps320(rank: 2, badge: '320k'),
  kbps128(rank: 1, badge: '128k'),
  unknown(rank: 0, badge: 'STREAM');

  const AudioQuality({required this.rank, required this.badge});

  final int rank;
  final String badge;

  static AudioQuality fromKey(String? key) {
    switch ((key ?? '').toLowerCase()) {
      case 'flac':
        return AudioQuality.flac;
      case 'kbps320':
      case '320k':
      case '320':
        return AudioQuality.kbps320;
      case 'kbps128':
      case '128k':
      case '128':
        return AudioQuality.kbps128;
      default:
        return AudioQuality.unknown;
    }
  }

  static AudioQuality fromFormatAndBitrate(String format, int bitrateKbps) {
    final lower = format.toLowerCase();
    if (lower.contains('flac')) return AudioQuality.flac;
    if (bitrateKbps >= 256 || lower.contains('320')) return AudioQuality.kbps320;
    if (bitrateKbps > 0 || lower.contains('mp3') || lower.contains('128') || lower.contains('ogg')) {
      return AudioQuality.kbps128;
    }
    return AudioQuality.unknown;
  }
}

class Track {
  const Track({
    required this.id,
    required this.title,
    required this.artist,
    required this.source,
    required this.streamUrl,
    this.fallbackStreamUrl,
    this.artworkUrl,
    this.durationSeconds = 0,
    this.quality = AudioQuality.unknown,
    this.bitrateKbps = 0,
    this.formatLabel = 'MP3',
    this.tags = const [],
    this.license,
    this.localFilePath,
    this.addedAtMs = 0,
  });

  final String id;
  final String title;
  final String artist;
  final TrackSource source;
  final String streamUrl;
  final String? fallbackStreamUrl;
  final String? artworkUrl;
  final int durationSeconds;
  final AudioQuality quality;
  final int bitrateKbps;
  final String formatLabel;
  final List<String> tags;
  final String? license;
  final String? localFilePath;
  final int addedAtMs;

  bool get isCachedOffline => localFilePath != null && localFilePath!.isNotEmpty;

  String get formattedDuration => formatDuration(durationSeconds);

  String get subtitle {
    final parts = <String>[source.label];
    if (artist.trim().isNotEmpty) {
      parts.add(artist.trim());
    }
    return parts.join(' • ');
  }

  Track copyWith({
    String? id,
    String? title,
    String? artist,
    TrackSource? source,
    String? streamUrl,
    String? fallbackStreamUrl,
    String? artworkUrl,
    int? durationSeconds,
    AudioQuality? quality,
    int? bitrateKbps,
    String? formatLabel,
    List<String>? tags,
    String? license,
    String? localFilePath,
    bool clearLocalFilePath = false,
    int? addedAtMs,
  }) {
    return Track(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      source: source ?? this.source,
      streamUrl: streamUrl ?? this.streamUrl,
      fallbackStreamUrl: fallbackStreamUrl ?? this.fallbackStreamUrl,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      quality: quality ?? this.quality,
      bitrateKbps: bitrateKbps ?? this.bitrateKbps,
      formatLabel: formatLabel ?? this.formatLabel,
      tags: tags ?? this.tags,
      license: license ?? this.license,
      localFilePath: clearLocalFilePath ? null : (localFilePath ?? this.localFilePath),
      addedAtMs: addedAtMs ?? this.addedAtMs,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'title': title,
      'artist': artist,
      'source': source.name,
      'stream_url': streamUrl,
      'fallback_stream_url': fallbackStreamUrl,
      'artwork_url': artworkUrl,
      'duration_seconds': durationSeconds,
      'quality': quality.name,
      'bitrate_kbps': bitrateKbps,
      'format_label': formatLabel,
      'tags_json': jsonEncode(tags),
      'license': license,
      'local_file_path': localFilePath,
      'added_at_ms': addedAtMs > 0 ? addedAtMs : DateTime.now().millisecondsSinceEpoch,
    };
  }

  factory Track.fromMap(Map<String, Object?> map) {
    final rawTags = map['tags_json'] as String?;
    List<String> decodedTags = const [];
    if (rawTags != null && rawTags.isNotEmpty) {
      try {
        final list = jsonDecode(rawTags);
        if (list is List) {
          decodedTags = list.map((e) => e.toString()).toList();
        }
      } catch (_) {
        decodedTags = const [];
      }
    }

    return Track(
      id: (map['id'] ?? '').toString(),
      title: (map['title'] ?? 'Untitled').toString(),
      artist: (map['artist'] ?? 'Unknown Artist').toString(),
      source: TrackSource.fromKey(map['source'] as String?),
      streamUrl: (map['stream_url'] ?? '').toString(),
      fallbackStreamUrl: map['fallback_stream_url'] as String?,
      artworkUrl: map['artwork_url'] as String?,
      durationSeconds: (map['duration_seconds'] as num?)?.toInt() ?? 0,
      quality: AudioQuality.fromKey(map['quality'] as String?),
      bitrateKbps: (map['bitrate_kbps'] as num?)?.toInt() ?? 0,
      formatLabel: (map['format_label'] ?? 'MP3').toString(),
      tags: decodedTags,
      license: map['license'] as String?,
      localFilePath: map['local_file_path'] as String?,
      addedAtMs: (map['added_at_ms'] as num?)?.toInt() ?? 0,
    );
  }
}

class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    required this.createdAtMs,
    this.trackCount = 0,
  });

  final int id;
  final String name;
  final int createdAtMs;
  final int trackCount;
}

/// Strictly ranks audio tracks: FLAC > 320kbps > 128kbps > unknown.
List<Track> sortTracksByQuality(List<Track> tracks) {
  final copy = List<Track>.from(tracks);
  copy.sort((a, b) {
    final rankDiff = b.quality.rank.compareTo(a.quality.rank);
    if (rankDiff != 0) return rankDiff;
    final bitrateDiff = b.bitrateKbps.compareTo(a.bitrateKbps);
    if (bitrateDiff != 0) return bitrateDiff;
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });
  return copy;
}

final RegExp _rtlUnicodePattern = RegExp(
  r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]',
);

/// Detects Urdu / Arabic script so titles and artists render RTL-safely.
bool containsRtlText(String text) => _rtlUnicodePattern.hasMatch(text);

String formatDuration(int totalSeconds) {
  if (totalSeconds <= 0) return '--:--';
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:$mm:$ss';
  }
  return '$mm:$ss';
}
