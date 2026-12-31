import 'package:flutter_test/flutter_test.dart';
import 'package:nicestream/models/track.dart';
import 'package:nicestream/services/archive_service.dart';
import 'package:nicestream/services/audius_service.dart';
import 'package:nicestream/services/jamendo_service.dart';

void main() {
  group('Track sorting & RTL helpers', () {
    test('sorts strictly FLAC > 320kbps > 128kbps > unknown', () {
      const unknown = Track(
        id: 'u1',
        title: 'Unknown Track',
        artist: 'Artist',
        source: TrackSource.archive,
        streamUrl: 'https://archive.org/download/u1/file.ogg',
        quality: AudioQuality.unknown,
        bitrateKbps: 0,
      );
      const mp3Low = Track(
        id: 'l1',
        title: 'Lo-Fi Ghazal',
        artist: 'Artist',
        source: TrackSource.archive,
        streamUrl: 'https://archive.org/download/l1/file.mp3',
        quality: AudioQuality.kbps128,
        bitrateKbps: 128,
      );
      const mp3High = Track(
        id: 'h1',
        title: 'Indie Track',
        artist: 'Artist',
        source: TrackSource.audius,
        streamUrl: 'https://api.audius.co/v1/tracks/h1/stream',
        quality: AudioQuality.kbps320,
        bitrateKbps: 320,
      );
      const flac = Track(
        id: 'f1',
        title: 'Archival Master',
        artist: 'Artist',
        source: TrackSource.archive,
        streamUrl: 'https://archive.org/download/f1/file.flac',
        quality: AudioQuality.flac,
        bitrateKbps: 1000,
      );

      final sorted = sortTracksByQuality([unknown, mp3Low, mp3High, flac]);
      expect(sorted.map((t) => t.id).toList(), ['f1', 'h1', 'l1', 'u1']);
    });

    test('detects Urdu/Arabic RTL script cleanly', () {
      expect(containsRtlText('محفلِ یاد'), isTrue);
      expect(containsRtlText('Mehfil-e-Yaad'), isFalse);
      expect(containsRtlText('महफ़िल-ए-याद'), isFalse);
    });

    test('formats durations cleanly', () {
      expect(formatDuration(0), '--:--');
      expect(formatDuration(258), '04:18');
      expect(formatDuration(3725), '1:02:05');
    });
  });

  group('AudiusService JSON parsing', () {
    test('parses streamable tracks and skips non-streamable items', () {
      const sampleJson = '''
      {
        "data": [
          {
            "id": "abc123",
            "title": "Raat Ki Baat",
            "duration": 258,
            "is_streamable": true,
            "genre": "Indie Urdu",
            "tags": "ghazal,acoustic",
            "user": { "name": "Ayesha Indie" },
            "artwork": { "480x480": "https://img.example/480.jpg" }
          },
          {
            "id": "blocked1",
            "title": "Unavailable Track",
            "duration": 100,
            "is_streamable": false,
            "user": { "name": "Nobody" }
          }
        ]
      }
      ''';

      final tracks = AudiusService.parseTracksResponse(
        sampleJson,
        apiBase: 'https://node.audius.test',
      );
      expect(tracks.length, 1);
      final t = tracks.first;
      expect(t.id, 'audius:abc123');
      expect(t.title, 'Raat Ki Baat');
      expect(t.artist, 'Ayesha Indie');
      expect(t.quality, AudioQuality.kbps320);
      expect(t.streamUrl, 'https://node.audius.test/v1/tracks/abc123/stream?app_name=NiceStream');
      expect(t.fallbackStreamUrl, 'https://api.audius.co/v1/tracks/abc123/stream?app_name=NiceStream');
      expect(t.artworkUrl, 'https://img.example/480.jpg');
    });
  });

  group('ArchiveService JSON parsing', () {
    test('prefers FLAC primary stream and MP3 fallback from metadata', () {
      const metadataJson = '''
      {
        "metadata": {
          "title": "Mehfil-e-Yaad (Live)",
          "creator": "Archival Recital",
          "licenseurl": "https://creativecommons.org/licenses/by/4.0/"
        },
        "files": [
          { "name": "recital_128.mp3", "format": "128Kbps MP3", "bitrate": "128", "length": "05:42" },
          { "name": "recital_master.flac", "format": "Flac", "length": "342.1" },
          { "name": "recital_320.mp3", "format": "VBR MP3", "bitrate": "320", "length": "05:42" },
          { "name": "meta.xml", "format": "Metadata" }
        ]
      }
      ''';

      final track = ArchiveService.parseMetadataToTrack('mehfil-archive-01', metadataJson);
      expect(track, isNotNull);
      expect(track!.quality, AudioQuality.flac);
      expect(track.streamUrl, contains('recital_master.flac'));
      expect(track.fallbackStreamUrl, contains('recital_320.mp3'));
      expect(track.durationSeconds, 342);
      expect(track.source, TrackSource.archive);
    });

    test('parses advancedsearch docs safely', () {
      const searchJson = '''
      {
        "response": {
          "docs": [
            {
              "identifier": "sufi-kalam-1978",
              "title": ["Sufi Kalam Live"],
              "creator": "Classic Ensemble",
              "subject": ["sufi", "urdu", "qawwali"]
            }
          ]
        }
      }
      ''';
      final docs = ArchiveService.parseSearchDocs(searchJson);
      expect(docs.length, 1);
      expect(docs.first.identifier, 'sufi-kalam-1978');
      expect(docs.first.title, 'Sufi Kalam Live');
      expect(docs.first.subjects, contains('qawwali'));
    });
  });

  group('JamendoService JSON parsing', () {
    test('parses non-commercial CC tracks cleanly', () {
      const json = '''
      {
        "results": [
          {
            "id": "99",
            "name": "Sitar Breeze",
            "artist_name": "Raga Collective",
            "audio": "https://mp3d.jamendo.com/?trackid=99",
            "duration": 210,
            "license_ccurl": "http://creativecommons.org/licenses/by-nc/3.0/"
          }
        ]
      }
      ''';
      final tracks = JamendoService.parseTracksResponse(json);
      expect(tracks.length, 1);
      expect(tracks.first.source, TrackSource.jamendo);
      expect(tracks.first.title, 'Sitar Breeze');
    });
  });
}
