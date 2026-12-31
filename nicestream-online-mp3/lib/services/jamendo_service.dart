import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/track.dart';

/// Optional non-commercial Creative Commons fallback using Jamendo API.
/// Supply your own key via `--dart-define=JAMENDO_CLIENT_ID=...` (zero hardcoded secrets).
class JamendoService {
  JamendoService({
    http.Client? client,
    String? clientId,
    this.timeout = const Duration(seconds: 10),
  })  : _client = client ?? http.Client(),
        clientId = clientId ?? const String.fromEnvironment('JAMENDO_CLIENT_ID');

  final http.Client _client;
  final String clientId;
  final Duration timeout;

  bool get isConfigured => clientId.trim().isNotEmpty;

  Future<List<Track>> searchTracks(String query, {int limit = 15, String? tag}) async {
    if (!isConfigured) return const [];
    final q = query.trim().isEmpty ? 'india pakistan classical' : query.trim();
    final params = <String, String>{
      'client_id': clientId.trim(),
      'format': 'json',
      'limit': limit.clamp(1, 30).toString(),
      'audioformat': 'mp32',
      'search': q,
    };
    if (tag != null && tag.trim().isNotEmpty && tag.toLowerCase() != 'all') {
      params['tags'] = tag.trim().toLowerCase();
    }
    final uri = Uri.https('api.jamendo.com', '/v3.0/tracks/', params);
    try {
      final resp = await _client
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(timeout);
      if (resp.statusCode != 200) return const [];
      return parseTracksResponse(resp.body);
    } on TimeoutException {
      return const [];
    } catch (_) {
      return const [];
    }
  }

  static List<Track> parseTracksResponse(String jsonBody) {
    final decoded = jsonDecode(jsonBody);
    if (decoded is! Map || decoded['results'] is! List) return const [];
    final list = <Track>[];
    for (final raw in decoded['results'] as List) {
      if (raw is! Map) continue;
      final id = (raw['id'] ?? '').toString().trim();
      final title = (raw['name'] ?? '').toString().trim();
      final streamUrl = (raw['audio'] ?? '').toString().trim();
      if (id.isEmpty || title.isEmpty || streamUrl.isEmpty) continue;
      list.add(
        Track(
          id: 'jamendo:$id',
          title: title,
          artist: (raw['artist_name'] ?? 'CC Artist').toString().trim(),
          source: TrackSource.jamendo,
          streamUrl: streamUrl,
          artworkUrl: raw['image']?.toString(),
          durationSeconds: (raw['duration'] as num?)?.round() ?? 0,
          quality: AudioQuality.kbps128,
          bitrateKbps: 192,
          formatLabel: 'MP3 CC',
          tags: const ['Creative Commons'],
          license: raw['license_ccurl']?.toString() ?? 'Creative Commons',
        ),
      );
    }
    return sortTracksByQuality(list);
  }
}
