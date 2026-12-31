import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/track.dart';
import '../services/archive_service.dart';
import '../services/audio_player_service.dart';
import '../services/audius_service.dart';
import '../services/jamendo_service.dart';
import '../services/library_store.dart';

enum SourceFilter {
  all('All Sources'),
  audius('Audius'),
  archive('Archive'),
  jamendo('Jamendo CC');

  const SourceFilter(this.label);
  final String label;
}

const List<String> kDiscoveryTags = [
  'All',
  'Ghazal',
  'Sufi',
  'Indie',
  'Archive',
  '320k',
  'FLAC',
  'Coke Studio',
  'Hindi',
  'Urdu',
  'Punjabi',
  'Classical',
  'Instrumental',
];

final audioHandlerProvider = Provider<NiceStreamAudioHandler>((ref) {
  throw UnimplementedError('audioHandlerProvider must be overridden in main().');
});

final audiusServiceProvider = Provider<AudiusService>((ref) => AudiusService());
final archiveServiceProvider = Provider<ArchiveService>((ref) => ArchiveService());
final jamendoServiceProvider = Provider<JamendoService>((ref) => JamendoService());

final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.dark);
final sourceFilterProvider = StateProvider<SourceFilter>((ref) => SourceFilter.all);
final selectedTagProvider = StateProvider<String>((ref) => 'All');
final searchQueryProvider = StateProvider<String>((ref) => '');
final activeTabProvider = StateProvider<int>((ref) => 0);

final currentTrackProvider = StreamProvider<Track?>((ref) {
  return ref.watch(audioHandlerProvider).currentTrackStream;
});

final isPlayingProvider = StreamProvider<bool>((ref) {
  return ref.watch(audioHandlerProvider).playingStream;
});

final positionProvider = StreamProvider<Duration>((ref) {
  return ref.watch(audioHandlerProvider).positionStream;
});

final durationProvider = StreamProvider<Duration?>((ref) {
  return ref.watch(audioHandlerProvider).durationStream;
});

final queueTracksProvider = StreamProvider<List<Track>>((ref) {
  return ref.watch(audioHandlerProvider).queueTracksStream;
});

final playbackErrorProvider = StreamProvider<String>((ref) {
  return ref.watch(audioHandlerProvider).errorStream;
});

final searchResultsProvider = FutureProvider<List<Track>>((ref) async {
  final query = ref.watch(searchQueryProvider).trim();
  final tag = ref.watch(selectedTagProvider);
  final sourceFilter = ref.watch(sourceFilterProvider);

  final audius = ref.watch(audiusServiceProvider);
  final archive = ref.watch(archiveServiceProvider);
  final jamendo = ref.watch(jamendoServiceProvider);

  final wantAudius = (sourceFilter == SourceFilter.all || sourceFilter == SourceFilter.audius) &&
      tag != 'Archive' &&
      tag != 'FLAC';
  final wantArchive = sourceFilter == SourceFilter.all ||
      sourceFilter == SourceFilter.archive ||
      tag == 'Archive' ||
      tag == 'FLAC';
  final wantJamendo = (sourceFilter == SourceFilter.all || sourceFilter == SourceFilter.jamendo) &&
      jamendo.isConfigured &&
      tag != 'FLAC';

  final effectiveTag = (tag == 'All' || tag == 'Archive' || tag == '320k' || tag == 'FLAC')
      ? null
      : tag;

  final futures = <Future<List<Track>>>[];
  if (wantAudius) {
    futures.add(
      query.isEmpty && effectiveTag == null
          ? audius.searchTracks('hindi urdu ghazal sufi indie', limit: 15)
          : audius.searchTracks(query, limit: 18, tag: effectiveTag),
    );
  }
  if (wantArchive) {
    futures.add(
      archive.searchTracks(query, rows: 12, tag: effectiveTag),
    );
  }
  if (wantJamendo) {
    futures.add(
      jamendo.searchTracks(query, limit: 12, tag: effectiveTag),
    );
  }

  final batches = await Future.wait(futures);
  final merged = <Track>[];
  final seen = <String>{};
  for (final batch in batches) {
    for (final track in batch) {
      if (seen.add(track.id)) {
        merged.add(track);
      }
    }
  }

  // Apply explicit quality filter chips cleanly.
  final filtered = merged.where((track) {
    if (tag == 'FLAC') return track.quality == AudioQuality.flac;
    if (tag == '320k') return track.quality == AudioQuality.kbps320 || track.bitrateKbps >= 256;
    if (tag == 'Archive') return track.source == TrackSource.archive;
    return true;
  }).toList();

  return sortTracksByQuality(filtered);
});

class FavoritesNotifier extends AsyncNotifier<List<Track>> {
  @override
  Future<List<Track>> build() => LibraryStore.instance.getFavorites();

  Future<bool> toggle(Track track) async {
    final added = await LibraryStore.instance.toggleFavorite(track);
    state = AsyncData(await LibraryStore.instance.getFavorites());
    return added;
  }
}

final favoritesProvider =
    AsyncNotifierProvider<FavoritesNotifier, List<Track>>(FavoritesNotifier.new);

class HistoryNotifier extends AsyncNotifier<List<Track>> {
  @override
  Future<List<Track>> build() => LibraryStore.instance.getHistory();

  Future<void> refresh() async {
    state = AsyncData(await LibraryStore.instance.getHistory());
  }

  Future<void> clear() async {
    await LibraryStore.instance.clearHistory();
    state = const AsyncData([]);
  }
}

final historyProvider =
    AsyncNotifierProvider<HistoryNotifier, List<Track>>(HistoryNotifier.new);

class PlaylistsNotifier extends AsyncNotifier<List<Playlist>> {
  @override
  Future<List<Playlist>> build() => LibraryStore.instance.getPlaylists();

  Future<void> create(String name) async {
    if (name.trim().isEmpty) return;
    await LibraryStore.instance.createPlaylist(name.trim());
    state = AsyncData(await LibraryStore.instance.getPlaylists());
  }

  Future<void> addTrack(int playlistId, Track track) async {
    await LibraryStore.instance.addTrackToPlaylist(playlistId, track);
    state = AsyncData(await LibraryStore.instance.getPlaylists());
  }

  Future<void> delete(int playlistId) async {
    await LibraryStore.instance.deletePlaylist(playlistId);
    state = AsyncData(await LibraryStore.instance.getPlaylists());
  }
}

final playlistsProvider =
    AsyncNotifierProvider<PlaylistsNotifier, List<Playlist>>(PlaylistsNotifier.new);

class DownloadsNotifier extends AsyncNotifier<List<Track>> {
  @override
  Future<List<Track>> build() => LibraryStore.instance.getDownloads();

  Future<Track> cacheTrack(
    Track track, {
    void Function(double progress)? onProgress,
  }) async {
    final saved = await LibraryStore.instance.downloadAndCacheTrack(
      track,
      onProgress: onProgress,
    );
    state = AsyncData(await LibraryStore.instance.getDownloads());
    return saved;
  }

  Future<void> remove(String trackId) async {
    await LibraryStore.instance.removeDownload(trackId);
    state = AsyncData(await LibraryStore.instance.getDownloads());
  }
}

final downloadsProvider =
    AsyncNotifierProvider<DownloadsNotifier, List<Track>>(DownloadsNotifier.new);

final activeDownloadProgressProvider =
    StateProvider<Map<String, double>>((ref) => const {});
