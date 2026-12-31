import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/track.dart';

class ArchiveSearchDoc {
  const ArchiveSearchDoc({
    required this.identifier,
    required this.title,
    required this.creator,
    this.licenseUrl,
    this.subjects = const [],
  });

  final String identifier;
  final String title;
  final String creator;
  final String? licenseUrl;
  final List<String> subjects;
}

class _AudioFileCandidate {
  const _AudioFileCandidate({
    required this.name,
    required this.url,
    required this.quality,
    required this.bitrateKbps,
    required this.formatLabel,
    required this.durationSeconds,
  });

  final String name;
  final String url;
  final AudioQuality quality;
  final int bitrateKbps;
  final String formatLabel;
  final int durationSeconds;
}

/// Keyless client for Internet Archive Audio (https://archive.org).
/// Targets archival / public-domain India & Pakistan recordings, ghazals, Sufi, and classical recitals.
class ArchiveService {
  ArchiveService({
    http.Client? client,
    this.timeout = const Duration(seconds: 12),
  }) : _client = client ?? http.Client();

  static const String _base = 'https://archive.org';
  final http.Client _client;
  final Duration timeout;

  static String buildSearchQuery(String query, {String? tag}) {
    final cleanQuery = query.trim();
    final cleanTag = (tag ?? '').trim();
    final hasTag = cleanTag.isNotEmpty &&
        cleanTag.toLowerCase() != 'all' &&
        cleanTag.toLowerCase() != 'archive' &&
        cleanTag.toLowerCase() != 'flac' &&
        cleanTag.toLowerCase() != '320k';

    final buffer = StringBuffer('mediatype:(audio)');
    if (cleanQuery.isNotEmpty) {
      final escaped = cleanQuery.replaceAll('"', '');
      buffer.write(' AND ("$escaped" OR $escaped)');
    }
    if (hasTag) {
      final escapedTag = cleanTag.replaceAll('"', '');
      buffer.write(' AND ("$escapedTag")');
    } else if (cleanQuery.isEmpty) {
      buffer.write(
        ' AND (ghazal OR sufi OR qawwali OR hindustani OR classical OR urdu OR hindi OR punjabi OR "india" OR "pakistan")',
      );
    }
    return buffer.toString();
  }

  Future<List<Track>> searchTracks(
    String query, {
    int rows = 14,
    String? tag,
  }) async {
    final q = buildSearchQuery(query, tag: tag);
    final searchUri = Uri.parse('$_base/advancedsearch.php').replace(
      queryParameters: {
        'q': q,
        'fl[]': ['identifier', 'title', 'creator', 'subject', 'licenseurl'],
        'sort[]': 'downloads desc',
        'rows': rows.clamp(1, 30).toString(),
        'page': '1',
        'output': 'json',
      },
    );

    try {
      final resp = await _client
          .get(
            searchUri,
            headers: const {
              'Accept': 'application/json',
              'User-Agent': 'NiceStream/1.0 (+https://github.com/Md-Meraj-Hasan/Online-MP3)',
            },
          )
          .timeout(timeout);
      if (resp.statusCode != 200) return const [];
      final docs = parseSearchDocs(resp.body);
      if (docs.isEmpty) return const [];

      // Bounded parallel metadata resolution so we stay fast & polite to Archive.org.
      final resolved = <Track>[];
      const batchSize = 4;
      for (var i = 0; i < docs.length; i += batchSize) {
        final slice = docs.sublist(
          i,
          (i + batchSize) > docs.length ? docs.length : (i + batchSize),
        );
        final batch = await Future.wait(slice.map(_resolveDocToTrack));
        for (final t in batch) {
          if (t != null) resolved.add(t);
        }
      }
      return sortTracksByQuality(resolved);
    } on TimeoutException {
      return const [];
    } catch (_) {
      return const [];
    }
  }

  Future<Track?> _resolveDocToTrack(ArchiveSearchDoc doc) async {
    try {
      final uri = Uri.parse('$_base/metadata/${Uri.encodeComponent(doc.identifier)}');
      final resp = await _client
          .get(
            uri,
            headers: const {
              'Accept': 'application/json',
              'User-Agent': 'NiceStream/1.0 (+https://github.com/Md-Meraj-Hasan/Online-MP3)',
            },
          )
          .timeout(timeout);
      if (resp.statusCode != 200) return null;
      return parseMetadataToTrack(
        doc.identifier,
        resp.body,
        fallbackTitle: doc.title,
        fallbackCreator: doc.creator,
        licenseUrl: doc.licenseUrl,
        subjects: doc.subjects,
      );
    } catch (_) {
      return null;
    }
  }

  static List<ArchiveSearchDoc> parseSearchDocs(String jsonBody) {
    final decoded = jsonDecode(jsonBody);
    if (decoded is! Map) return const [];
    final response = decoded['response'];
    if (response is! Map || response['docs'] is! List) return const [];

    final docs = <ArchiveSearchDoc>[];
    for (final raw in response['docs'] as List) {
      if (raw is! Map) continue;
      final identifier = (raw['identifier'] ?? '').toString().trim();
      if (identifier.isEmpty) continue;

      final titleRaw = raw['title'];
      final title = titleRaw is List
          ? titleRaw.map((e) => e.toString()).join(' ')
          : (titleRaw ?? identifier).toString().trim();

      final creatorRaw = raw['creator'];
      final creator = creatorRaw is List
          ? creatorRaw.map((e) => e.toString()).join(', ')
          : (creatorRaw ?? 'Archival Recording').toString().trim();

      final subjectRaw = raw['subject'];
      final subjects = <String>[];
      if (subjectRaw is List) {
        subjects.addAll(subjectRaw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty));
      } else if (subjectRaw is String && subjectRaw.trim().isNotEmpty) {
        subjects.add(subjectRaw.trim());
      }

      docs.add(
        ArchiveSearchDoc(
          identifier: identifier,
          title: title.isEmpty ? identifier : title,
          creator: creator.isEmpty ? 'Archival Recording' : creator,
          licenseUrl: raw['licenseurl']?.toString(),
          subjects: subjects.take(6).toList(),
        ),
      );
    }
    return docs;
  }

  static Track? parseMetadataToTrack(
    String identifier,
    String jsonBody, {
    String? fallbackTitle,
    String? fallbackCreator,
    String? licenseUrl,
    List<String> subjects = const [],
  }) {
    final decoded = jsonDecode(jsonBody);
    if (decoded is! Map || decoded['files'] is! List) return null;

    final metadata = decoded['metadata'] is Map ? decoded['metadata'] as Map : const {};
    final candidates = <_AudioFileCandidate>[];

    for (final raw in decoded['files'] as List) {
      if (raw is! Map) continue;
      final name = (raw['name'] ?? '').toString().trim();
      final format = (raw['format'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      if (!_isSupportedAudioFile(name, format)) continue;

      final bitrate = _parseBitrateKbps(raw['bitrate'], format, name);
      final quality = AudioQuality.fromFormatAndBitrate(format, bitrate);
      final duration = _parseDurationSeconds(raw['length']);
      final encodedPath = name.split('/').map(Uri.encodeComponent).join('/');
      final url = '$_base/download/${Uri.encodeComponent(identifier)}/$encodedPath';
      final label = quality == AudioQuality.flac
          ? 'FLAC'
          : bitrate > 0
              ? 'MP3 ${bitrate}k'
              : format.isNotEmpty
                  ? format
                  : 'MP3';

      candidates.add(
        _AudioFileCandidate(
          name: name,
          url: url,
          quality: quality,
          bitrateKbps: bitrate,
          formatLabel: label,
          durationSeconds: duration,
        ),
      );
    }

    if (candidates.isEmpty) return null;

    candidates.sort((a, b) {
      final rankDiff = b.quality.rank.compareTo(a.quality.rank);
      if (rankDiff != 0) return rankDiff;
      final brDiff = b.bitrateKbps.compareTo(a.bitrateKbps);
      if (brDiff != 0) return brDiff;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    final best = candidates.first;
    final fallback = candidates.length > 1
        ? candidates.firstWhere(
            (c) => c.url != best.url && c.quality != AudioQuality.flac,
            orElse: () => candidates[1],
          )
        : null;

    final title = _readMetaString(metadata['title']) ?? fallbackTitle ?? identifier;
    final artist = _readMetaString(metadata['creator']) ?? fallbackCreator ?? 'Archival Recording';
    final license = _readMetaString(metadata['licenseurl']) ?? licenseUrl ?? 'Internet Archive Public Access';

    return Track(
      id: 'archive:$identifier',
      title: title,
      artist: artist,
      source: TrackSource.archive,
      streamUrl: best.url,
      fallbackStreamUrl: fallback?.url,
      artworkUrl: '$_base/services/img/${Uri.encodeComponent(identifier)}',
      durationSeconds: best.durationSeconds,
      quality: best.quality,
      bitrateKbps: best.bitrateKbps,
      formatLabel: best.formatLabel,
      tags: subjects.isNotEmpty ? subjects : const ['Archive'],
      license: license,
    );
  }

  static bool _isSupportedAudioFile(String name, String format) {
    final lowerName = name.toLowerCase();
    final lowerFmt = format.toLowerCase();
    if (lowerName.endsWith('_spectrogram.png') || lowerName.endsWith('.xml')) {
      return false;
    }
    return lowerFmt.contains('flac') ||
        lowerFmt.contains('mp3') ||
        lowerFmt.contains('ogg vorbis') ||
        lowerName.endsWith('.flac') ||
        lowerName.endsWith('.mp3') ||
        lowerName.endsWith('.ogg') ||
        lowerName.endsWith('.m4a');
  }

  static int _parseBitrateKbps(Object? rawBitrate, String format, String name) {
    final direct = int.tryParse(rawBitrate?.toString().trim() ?? '');
    if (direct != null && direct > 0) return direct;
    final text = '$format $name'.toLowerCase();
    if (text.contains('flac')) return 1000;
    if (text.contains('320')) return 320;
    if (text.contains('256')) return 256;
    if (text.contains('192')) return 192;
    if (text.contains('128')) return 128;
    if (text.contains('vbr')) return 192;
    return 0;
  }

  static int _parseDurationSeconds(Object? rawLength) {
    if (rawLength == null) return 0;
    final str = rawLength.toString().trim();
    if (str.isEmpty) return 0;
    final numVal = double.tryParse(str);
    if (numVal != null) return numVal.round();
    final parts = str.split(':').map((e) => int.tryParse(e.trim()) ?? 0).toList();
    if (parts.length == 2) return parts[0] * 60 + parts[1];
    if (parts.length == 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
    return 0;
  }

  static String? _readMetaString(Object? value) {
    if (value == null) return null;
    if (value is List) {
      final joined = value.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).join(', ');
      return joined.isEmpty ? null : joined;
    }
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }
}
