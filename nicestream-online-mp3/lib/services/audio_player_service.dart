import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import '../models/track.dart';
import 'library_store.dart';

/// Background-capable streaming engine built on just_audio + audio_service.
/// Supports HTTP Range-aware streaming, next-track lazy preloading, fallback URL recovery,
/// gapless-friendly queue management, and Android Media Session / lock-screen controls.
class NiceStreamAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  NiceStreamAudioHandler() {
    _init();
  }

  static const Map<String, String> _streamHeaders = {
    'User-Agent': 'NiceStream/1.0 (+https://github.com/Md-Meraj-Hasan/Online-MP3)',
    'Accept': '*/*',
  };

  // Android-native audio effects. These improve clarity/loudness without
  // claiming to enable proprietary Dolby Atmos processing.
  final AndroidEqualizer _equalizer = AndroidEqualizer();
  final AndroidLoudnessEnhancer _loudnessEnhancer = AndroidLoudnessEnhancer();
  late final AudioPlayer _player = AudioPlayer(
    audioPipeline: AudioPipeline(
      androidAudioEffects: [_loudnessEnhancer, _equalizer],
    ),
  );
  final ConcatenatingAudioSource _playlist = ConcatenatingAudioSource(
    useLazyPreparation: true,
    children: [],
  );

  final List<Track> _queueTracks = [];
  final Set<String> _usedFallbackIds = {};
  final StreamController<Track?> _currentTrackController =
      StreamController<Track?>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();
  final StreamController<List<Track>> _queueTracksController =
      StreamController<List<Track>>.broadcast();

  Stream<Track?> get currentTrackStream => _currentTrackController.stream;
  Stream<String> get errorStream => _errorController.stream;
  Stream<List<Track>> get queueTracksStream => _queueTracksController.stream;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration> get bufferedPositionStream => _player.bufferedPositionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<bool> get playingStream => _player.playingStream;

  Track? get currentTrack {
    final idx = _player.currentIndex;
    if (idx == null || idx < 0 || idx >= _queueTracks.length) return null;
    return _queueTracks[idx];
  }

  List<Track> get queueTracks => List.unmodifiable(_queueTracks);

  Future<void> _init() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    // Enable supported Android processing by default; unsupported platforms
    // safely bypass these Android-only effects.
    try {
      await _equalizer.setEnabled(true);
      await _loudnessEnhancer.setTargetGain(0.8);
      await _loudnessEnhancer.setEnabled(true);
    } catch (_) {
      // Audio effects are optional and must never prevent playback.
    }

    _player.playbackEventStream.listen(
      _broadcastState,
      onError: (Object error, StackTrace _) {
        _handleStreamFailure(error);
      },
    );

    _player.currentIndexStream.listen((index) {
      if (index != null && index >= 0 && index < _queueTracks.length) {
        final track = _queueTracks[index];
        mediaItem.add(_toMediaItem(track));
        _currentTrackController.add(track);
        unawaited(LibraryStore.instance.recordHistory(track));
      } else {
        _currentTrackController.add(null);
      }
    });

    _player.durationStream.listen((dur) {
      final active = currentTrack;
      if (active != null && dur != null && dur > Duration.zero) {
        mediaItem.add(_toMediaItem(active, overrideDuration: dur));
      }
    });
  }

  AudioSource _buildSource(Track track, {bool useFallback = false}) {
    final item = _toMediaItem(track);
    if (!useFallback && track.isCachedOffline) {
      return AudioSource.file(track.localFilePath!, tag: item);
    }
    final chosenUrl = (useFallback && track.fallbackStreamUrl != null)
        ? track.fallbackStreamUrl!
        : track.streamUrl;
    return AudioSource.uri(
      Uri.parse(chosenUrl),
      headers: _streamHeaders,
      tag: item,
    );
  }

  MediaItem _toMediaItem(Track track, {Duration? overrideDuration}) {
    return MediaItem(
      id: track.id,
      title: track.title,
      artist: track.artist,
      album: '${track.source.label} • ${track.quality.badge}',
      duration: overrideDuration ??
          (track.durationSeconds > 0
              ? Duration(seconds: track.durationSeconds)
              : null),
      artUri: (track.artworkUrl != null && track.artworkUrl!.isNotEmpty)
          ? Uri.tryParse(track.artworkUrl!)
          : null,
      extras: {
        'source': track.source.name,
        'quality': track.quality.badge,
        'bitrateKbps': track.bitrateKbps,
      },
    );
  }

  Future<void> playQueue(List<Track> tracks, {int initialIndex = 0}) async {
    if (tracks.isEmpty) return;
    _usedFallbackIds.clear();
    _queueTracks
      ..clear()
      ..addAll(tracks);
    _queueTracksController.add(queueTracks);
    queue.add(_queueTracks.map(_toMediaItem).toList());

    final safeIndex = initialIndex.clamp(0, _queueTracks.length - 1);
    final sources = _queueTracks.map((t) => _buildSource(t)).toList();

    try {
      await _playlist.clear();
      await _playlist.addAll(sources);
      await _player.setAudioSource(
        _playlist,
        initialIndex: safeIndex,
        initialPosition: Duration.zero,
      );
      await _applyVoiceClarityPreset();
      final target = _queueTracks[safeIndex];
      mediaItem.add(_toMediaItem(target));
      _currentTrackController.add(target);
      await _player.play();
    } catch (error) {
      await _handleStreamFailure(error);
    }
  }

  /// A warm, smooth listening curve: gently support low mids while softening
  /// presence and treble to avoid sharp or piercing vocals. Band layout varies.
  Future<void> _applyVoiceClarityPreset() async {
    try {
      final parameters = await _equalizer.parameters;
      for (final band in parameters.bands) {
        final hz = band.centerFrequency;
        final gain = hz < 120
            ? 0.5
            : hz < 350
                ? 0.8
                : hz < 900
                    ? 0.3
                    : hz < 1800
                        ? 0.2
                        : hz < 5000
                            ? -0.8
                            : hz < 10000
                                ? -1.2
                                : -0.8;
        await band.setGain(gain.clamp(parameters.minDecibels, parameters.maxDecibels).toDouble());
      }
    } catch (_) {
      // Keep audio playback working on devices without an available EQ.
    }
  }

  Future<void> playTrack(Track track, {List<Track>? contextQueue}) async {
    final list = contextQueue != null && contextQueue.isNotEmpty
        ? contextQueue
        : <Track>[track];
    var idx = list.indexWhere((t) => t.id == track.id);
    if (idx < 0) {
      final merged = <Track>[track, ...list];
      await playQueue(merged, initialIndex: 0);
      return;
    }
    await playQueue(list, initialIndex: idx);
  }

  Future<void> enqueueNext(Track track) async {
    if (_queueTracks.isEmpty) {
      await playQueue([track]);
      return;
    }
    final insertIndex = ((_player.currentIndex ?? 0) + 1).clamp(0, _queueTracks.length);
    _queueTracks.insert(insertIndex, track);
    await _playlist.insert(insertIndex, _buildSource(track));
    _queueTracksController.add(queueTracks);
    queue.add(_queueTracks.map(_toMediaItem).toList());
  }

  Future<void> removeQueueItemAtIndex(int index) async {
    if (index < 0 || index >= _queueTracks.length) return;
    _queueTracks.removeAt(index);
    await _playlist.removeAt(index);
    _queueTracksController.add(queueTracks);
    queue.add(_queueTracks.map(_toMediaItem).toList());
  }

  Future<void> _handleStreamFailure(Object error) async {
    final idx = _player.currentIndex;
    final active = currentTrack;
    if (active != null &&
        idx != null &&
        active.fallbackStreamUrl != null &&
        active.fallbackStreamUrl != active.streamUrl &&
        !_usedFallbackIds.contains(active.id)) {
      _usedFallbackIds.add(active.id);
      _errorController.add('Primary stream failed for "${active.title}". Trying fallback...');
      try {
        await _playlist.removeAt(idx);
        await _playlist.insert(idx, _buildSource(active, useFallback: true));
        await _player.seek(Duration.zero, index: idx);
        await _player.play();
        return;
      } catch (_) {
        // Fall through to skipping next track.
      }
    }

    _errorController.add(
      active != null
          ? 'Could not stream "${active.title}" (${error.runtimeType}). Skipping to next.'
          : 'Playback stream unavailable.',
    );

    if (_player.hasNext) {
      await _player.seekToNext();
      await _player.play();
    }
  }

  void _broadcastState(PlaybackEvent event) {
    final playing = _player.playing;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: const {
          ProcessingState.idle: AudioProcessingState.idle,
          ProcessingState.loading: AudioProcessingState.loading,
          ProcessingState.buffering: AudioProcessingState.buffering,
          ProcessingState.ready: AudioProcessingState.ready,
          ProcessingState.completed: AudioProcessingState.completed,
        }[_player.processingState]!,
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: event.currentIndex,
      ),
    );
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() async {
    if (_player.hasNext) {
      await _player.seekToNext();
      await _player.play();
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (_player.position > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
    } else if (_player.hasPrevious) {
      await _player.seekToPrevious();
      await _player.play();
    }
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= _queueTracks.length) return;
    await _player.seek(Duration.zero, index: index);
    await _player.play();
  }

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  Future<void> dispose() async {
    await _currentTrackController.close();
    await _errorController.close();
    await _queueTracksController.close();
    await _player.dispose();
  }
}
