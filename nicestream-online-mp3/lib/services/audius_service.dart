import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/track.dart';

/// Keyless client for the public Audius API (https://api.audius.co/v1).
/// Zero API keys, zero ads, zero tracking headers.
class AudiusService {
  AudiusService({
    http.Client? client,
    this.appName = 'NiceStream',
    this.timeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client();

  static const String defaultApiBase = 'https://api.audius.co';
  final http.Client _client;
  final String appName;
  final Duration timeout;
  String? _resolvedHost;

  Future<String> _getApiBase() async {
    if (_resolvedHost != null) return _resolvedHost!;
    try {
      final resp = await _client
          .get(
            Uri.parse(defaultApiBase),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map && decoded['data'] is List) {
          final hosts = (decoded['data'] as List)
              .map((e) => e.toString().trim())
              .where((h) => h.startsWith('https://'))
              .toList();
          if (hosts.isNotEmpty) {
            _resolvedHost = hosts.first.replaceAll(RegExp(r'/+$'), '');
            return _resolvedHost!;
          }
        }
      }
    } catch (_) {
      // Fall back to default public gateway cleanly.
    }
    return defaultApiBase;
  }

  Future<List<Track>> getTrendingTracks({int limit = 25}) async {
    final base = await _getApiBase();
    final uri = Uri.parse('$base/v1/tracks/trending').replace(
      queryParameters: {
        'app_name': appName,
        'time': 'week',
        'limit': limit.clamp(1, 50).toString(),
      },
    );
    return _fetchTracks(uri, apiBase: base);
  }

  Future<List<Track>> searchTracks(
    String query, {
    int limit = 25,
    String? tag,
  }) async {
    final parts = <String>[
      if (query.trim().isNotEmpty) query.trim(),
      if (tag != null && tag.trim().isNotEmpty && tag.toLowerCase() != 'all')
        tag.trim(),
    ];
    final effectiveQuery =
        parts.isEmpty ? 'hindi urdu ghazal sufi indie' : parts.join(' ');
    final base = await _getApiBase();
    final uri = Uri.parse('$base/v1/tracks/search').replace(
      queryParameters: {
        'query': effectiveQuery,
        'app_name': appName,
        'limit': limit.clamp(1, 50).toString(),
      },
    );
    return _fetchTracks(uri, apiBase: base);
  }

  Future<List<Track>> _fetchTracks(
    Uri uri, {
    required String apiBase,
  }) async {
    try {
      final resp = await _client
          .get(
            uri,
            headers: const {
              'Accept': 'application/json',
              'User-Agent': 'NiceStream/1.0 (+https://github.com/Md-Meraj-Hasan/Online-MP3)',
            },
          )
          .timeout(timeout);
      if (resp.statusCode != 200) {
        if (apiBase != defaultApiBase) {
          _resolvedHost = null;
          final fallbackUri = uri.replace(
            host: Uri.parse(defaultApiBase).host,
          );
          final retry = await _client
              .get(fallbackUri, headers: const {'Accept': 'application/json'})
              .timeout(timeout);
          if (retry.statusCode == 200) {
            return parseTracksResponse(
              retry.body,
              apiBase: defaultApiBase,
              appName: appName,
            );
          }
        }
        return const [];
      }
      return parseTracksResponse(resp.body, apiBase: apiBase, appName: appName);
    } on TimeoutException {
      return const [];
    } catch (_) {
      return const [];
    }
  }

  static List<Track> parseTracksResponse(
    String jsonBody, {
    String apiBase = defaultApiBase,
    String appName = 'NiceStream',
  }) {
    final decoded = jsonDecode(jsonBody);
    if (decoded is! Map || decoded['data'] is! List) return const [];

    final base = apiBase.replaceAll(RegExp(r'/+$'), '');
    final items = decoded['data'] as List;
    final tracks = <Track>[];

    for (final raw in items) {
      if (raw is! Map) continue;
      final id = (raw['id'] ?? '').toString().trim();
      final title = (raw['title'] ?? '').toString().trim();
      if (id.isEmpty || title.isEmpty) continue;

      final isStreamable = raw['is_streamable'];
      if (isStreamable is bool && !isStreamable) continue;

      final user = raw['user'];
      final artist = user is Map
          ? (user['name'] ?? user['handle'] ?? 'Independent Artist').toString().trim()
          : 'Independent Artist';

      String? artworkUrl;
      final artwork = raw['artwork'];
      if (artwork is Map) {
        artworkUrl = (artwork['480x480'] ?? artwork['150x150'] ?? artwork['1000x1000'])
            ?.toString();
      }

      final duration = (raw['duration'] as num?)?.round() ?? 0;
      final rawTags = <String>[];
      if (raw['genre'] != null && raw['genre'].toString().trim().isNotEmpty) {
        rawTags.add(raw['genre'].toString().trim());
      }
      if (raw['mood'] != null && raw['mood'].toString().trim().isNotEmpty) {
        rawTags.add(raw['mood'].toString().trim());
      }
      final tagStr = raw['tags']?.toString() ?? '';
      if (tagStr.isNotEmpty) {
        for (final t in tagStr.split(',')) {
          final clean = t.trim();
          if (clean.isNotEmpty && !rawTags.contains(clean)) {
            rawTags.add(clean);
          }
        }
      }

      final encodedId = Uri.encodeComponent(id);
      final encodedApp = Uri.encodeQueryComponent(appName);
      final streamUrl = '$base/v1/tracks/$encodedId/stream?app_name=$encodedApp';
      final fallbackUrl =
          base != defaultApiBase ? '$defaultApiBase/v1/tracks/$encodedId/stream?app_name=$encodedApp' : null;

      tracks.add(
        Track(
          id: 'audius:$id',
          title: title,
          artist: artist,
          source: TrackSource.audius,
          streamUrl: streamUrl,
          fallbackStreamUrl: fallbackUrl,
          artworkUrl: artworkUrl,
          durationSeconds: duration,
          quality: AudioQuality.kbps320,
          bitrateKbps: 320,
          formatLabel: 'MP3 320k',
          tags: rawTags.take(6).toList(),
          license: raw['license']?.toString() ?? 'Audius Open Streaming',
        ),
      );
    }

    return sortTracksByQuality(tracks);
  }
}
