import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/track.dart';
import '../providers/nicestream_providers.dart';

class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(currentTrackProvider).valueOrNull ??
        ref.read(audioHandlerProvider).currentTrack;
    if (track == null) return const SizedBox.shrink();

    final isPlaying = ref.watch(isPlayingProvider).valueOrNull ?? false;
    final position = ref.watch(positionProvider).valueOrNull ?? Duration.zero;
    final streamDur = ref.watch(durationProvider).valueOrNull;
    final total = (streamDur != null && streamDur > Duration.zero)
        ? streamDur
        : Duration(seconds: track.durationSeconds);

    final favIds = (ref.watch(favoritesProvider).valueOrNull ?? const [])
        .map((t) => t.id)
        .toSet();
    final isFav = favIds.contains(track.id);

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    const accent = Color(0xFFFF4D5A);
    final maxMs = total.inMilliseconds > 0 ? total.inMilliseconds.toDouble() : 1.0;
    final posMs = position.inMilliseconds.clamp(0, total.inMilliseconds).toDouble();
    final progress = (posMs / maxMs).clamp(0.0, 1.0);
    final isRtl = containsRtlText(track.title);

    return GestureDetector(
      onTap: () => _openNowPlayingSheet(context),
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 4, 10, 8),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1A1A22) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isDark ? const Color(0xFF2C2C38) : const Color(0xFFE2E8F0),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.42 : 0.08),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(
              value: progress,
              minHeight: 2.5,
              backgroundColor: isDark ? const Color(0xFF2C2C38) : const Color(0xFFE2E8F0),
              valueColor: const AlwaysStoppedAnimation<Color>(accent),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 2),
              child: Row(
                children: [
                  _MiniArtwork(url: track.artworkUrl),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Directionality(
                          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
                          child: Text(
                            '${track.title} • ${track.quality.badge}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: isDark ? const Color(0xFF9CA3AF) : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.skip_previous_rounded),
                    tooltip: 'Previous',
                    onPressed: () => ref.read(audioHandlerProvider).skipToPrevious(),
                  ),
                  Material(
                    color: accent,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () {
                        final handler = ref.read(audioHandlerProvider);
                        if (isPlaying) {
                          handler.pause();
                        } else {
                          handler.play();
                        }
                      },
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(
                          isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.skip_next_rounded),
                    tooltip: 'Next',
                    onPressed: () => ref.read(audioHandlerProvider).skipToNext(),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                      color: isFav ? accent : null,
                      size: 21,
                    ),
                    tooltip: 'Favorite',
                    onPressed: () => ref.read(favoritesProvider.notifier).toggle(track),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.5,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                        activeTrackColor: accent,
                        thumbColor: accent,
                        inactiveTrackColor:
                            isDark ? const Color(0xFF333340) : const Color(0xFFE2E8F0),
                      ),
                      child: Slider(
                        value: posMs,
                        min: 0,
                        max: maxMs,
                        onChanged: total.inMilliseconds > 0
                            ? (v) => ref
                                .read(audioHandlerProvider)
                                .seek(Duration(milliseconds: v.round()))
                            : null,
                      ),
                    ),
                  ),
                  Text(
                    '${formatDuration(position.inSeconds)} / ${formatDuration(total.inSeconds)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: isDark ? const Color(0xFF9CA3AF) : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openNowPlayingSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _NowPlayingSheet(),
    );
  }
}

class _NowPlayingSheet extends ConsumerWidget {
  const _NowPlayingSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(currentTrackProvider).valueOrNull ??
        ref.read(audioHandlerProvider).currentTrack;
    final queue = ref.watch(queueTracksProvider).valueOrNull ??
        ref.read(audioHandlerProvider).queueTracks;
    final isPlaying = ref.watch(isPlayingProvider).valueOrNull ?? false;
    final position = ref.watch(positionProvider).valueOrNull ?? Duration.zero;
    final streamDur = ref.watch(durationProvider).valueOrNull;
    final downloads = ref.watch(downloadsProvider).valueOrNull ?? const [];
    final progressMap = ref.watch(activeDownloadProgressProvider);

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    const accent = Color(0xFFFF4D5A);

    if (track == null) {
      return const SizedBox.shrink();
    }

    final total = (streamDur != null && streamDur > Duration.zero)
        ? streamDur
        : Duration(seconds: track.durationSeconds);
    final maxMs = total.inMilliseconds > 0 ? total.inMilliseconds.toDouble() : 1.0;
    final posMs = position.inMilliseconds.clamp(0, total.inMilliseconds).toDouble();
    final isCached = downloads.any((d) => d.id == track.id);
    final dlProgress = progressMap[track.id];

    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF121218) : const Color(0xFFF8FAFC),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withOpacity(0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: SizedBox(
                    width: 220,
                    height: 220,
                    child: track.artworkUrl != null && track.artworkUrl!.isNotEmpty
                        ? Image.network(
                            track.artworkUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const _FallbackArtLarge(),
                          )
                        : const _FallbackArtLarge(),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Directionality(
                textDirection: containsRtlText(track.title)
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: Text(
                  track.title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${track.artist} • ${track.source.label} • ${track.formatLabel}',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: isDark ? const Color(0xFF9CA3AF) : const Color(0xFF64748B),
                ),
              ),
              if (track.license != null && track.license!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'License: ${track.license}',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: isDark ? const Color(0xFF6B7280) : const Color(0xFF94A3B8),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Slider(
                value: posMs,
                min: 0,
                max: maxMs,
                activeColor: accent,
                onChanged: total.inMilliseconds > 0
                    ? (v) => ref
                        .read(audioHandlerProvider)
                        .seek(Duration(milliseconds: v.round()))
                    : null,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(formatDuration(position.inSeconds), style: theme.textTheme.labelSmall),
                    Text(formatDuration(total.inSeconds), style: theme.textTheme.labelSmall),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton.filledTonal(
                    iconSize: 28,
                    icon: const Icon(Icons.skip_previous_rounded),
                    onPressed: () => ref.read(audioHandlerProvider).skipToPrevious(),
                  ),
                  const SizedBox(width: 20),
                  SizedBox(
                    width: 64,
                    height: 64,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        shape: const CircleBorder(),
                        padding: EdgeInsets.zero,
                      ),
                      onPressed: () {
                        final h = ref.read(audioHandlerProvider);
                        isPlaying ? h.pause() : h.play();
                      },
                      child: Icon(
                        isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        size: 36,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 20),
                  IconButton.filledTonal(
                    iconSize: 28,
                    icon: const Icon(Icons.skip_next_rounded),
                    onPressed: () => ref.read(audioHandlerProvider).skipToNext(),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: dlProgress != null
                        ? null
                        : () async {
                            if (isCached) {
                              await ref.read(downloadsProvider.notifier).remove(track.id);
                              return;
                            }
                            ref.read(activeDownloadProgressProvider.notifier).state = {
                              ...ref.read(activeDownloadProgressProvider),
                              track.id: 0.05,
                            };
                            try {
                              await ref.read(downloadsProvider.notifier).cacheTrack(
                                track,
                                onProgress: (p) {
                                  ref.read(activeDownloadProgressProvider.notifier).state = {
                                    ...ref.read(activeDownloadProgressProvider),
                                    track.id: p,
                                  };
                                },
                              );
                            } finally {
                              final next = Map<String, double>.from(
                                ref.read(activeDownloadProgressProvider),
                              )..remove(track.id);
                              ref.read(activeDownloadProgressProvider.notifier).state = next;
                            }
                          },
                    icon: Icon(
                      isCached
                          ? Icons.download_done_rounded
                          : Icons.download_for_offline_outlined,
                    ),
                    label: Text(
                      dlProgress != null
                          ? 'Caching ${(dlProgress * 100).round()}%'
                          : isCached
                              ? 'Cached Offline'
                              : 'Cache Offline',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => ref.read(favoritesProvider.notifier).toggle(track),
                    icon: const Icon(Icons.favorite_outline_rounded),
                    label: const Text('Toggle Favorite'),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Text(
                'Up Next Queue (${queue.length})',
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              ...List.generate(queue.length, (idx) {
                final item = queue[idx];
                final active = item.id == track.id;
                return ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  leading: Icon(
                    active ? Icons.equalizer_rounded : Icons.music_note_rounded,
                    color: active ? accent : null,
                  ),
                  title: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active ? accent : null,
                    ),
                  ),
                  subtitle: Text(
                    '${item.artist} • ${item.quality.badge}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    tooltip: 'Remove from queue',
                    onPressed: () => ref
                        .read(audioHandlerProvider)
                        .removeQueueItemAtIndex(idx),
                  ),
                  onTap: () => ref.read(audioHandlerProvider).skipToQueueItem(idx),
                );
              }),
            ],
          ),
        );
      },
    );
  }
}

class _MiniArtwork extends StatelessWidget {
  const _MiniArtwork({this.url});
  final String? url;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 46,
        height: 46,
        child: url != null && url!.isNotEmpty
            ? Image.network(
                url!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const _FallbackArtSmall(),
              )
            : const _FallbackArtSmall(),
      ),
    );
  }
}

class _FallbackArtSmall extends StatelessWidget {
  const _FallbackArtSmall();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF282834),
      child: const Icon(Icons.music_note_rounded, color: Color(0xFFFF4D5A), size: 24),
    );
  }
}

class _FallbackArtLarge extends StatelessWidget {
  const _FallbackArtLarge();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF242430),
      child: const Icon(Icons.library_music_rounded, color: Color(0xFFFF4D5A), size: 78),
    );
  }
}
