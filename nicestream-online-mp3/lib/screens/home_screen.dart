import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/track.dart';
import '../providers/nicestream_providers.dart';
import '../widgets/mini_player.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  StreamSubscription<String>? _errorSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _errorSub = ref.read(audioHandlerProvider).errorStream.listen((msg) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(msg)));
      });
    });
  }

  @override
  void dispose() {
    _errorSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeTab = ref.watch(activeTabProvider);
    final themeMode = ref.watch(themeModeProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const accent = Color(0xFFFF4D5A);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildTopBar(context, themeMode, isDark, accent),
            Expanded(
              child: IndexedStack(
                index: activeTab,
                children: const [
                  _DiscoverTab(),
                  _FavoritesTab(),
                  _DownloadsTab(),
                ],
              ),
            ),
            const MiniPlayer(),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: activeTab,
        indicatorColor: accent.withOpacity(0.18),
        backgroundColor: isDark ? const Color(0xFF121217) : Colors.white,
        onDestinationSelected: (idx) =>
            ref.read(activeTabProvider.notifier).state = idx,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded, color: accent),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.favorite_border_rounded),
            selectedIcon: Icon(Icons.favorite_rounded, color: accent),
            label: 'Favorites',
          ),
          NavigationDestination(
            icon: Icon(Icons.download_outlined),
            selectedIcon: Icon(Icons.download_rounded, color: accent),
            label: 'Downloads',
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    ThemeMode themeMode,
    bool isDark,
    Color accent,
  ) {
    final sourceFilter = ref.watch(sourceFilterProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.menu_rounded),
            tooltip: 'Playlists & History',
            onPressed: () => _showLibrarySheet(context),
          ),
          Text(
            'NiceStream',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: accent,
              letterSpacing: -0.4,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 8),
            child: Icon(Icons.music_note_rounded, size: 15, color: accent),
          ),
          const SizedBox(width: 8),
          Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E26) : const Color(0xFFEFF2F6),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark ? const Color(0xFF2E2E3A) : const Color(0xFFDDE3EC),
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<SourceFilter>(
                value: sourceFilter,
                isDense: true,
                dropdownColor: isDark ? const Color(0xFF1E1E26) : Colors.white,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
                onChanged: (next) {
                  if (next != null) {
                    ref.read(sourceFilterProvider.notifier).state = next;
                  }
                },
                items: SourceFilter.values
                    .map(
                      (s) => DropdownMenuItem<SourceFilter>(
                        value: s,
                        child: Text(s.label),
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
          const Spacer(),
          IconButton(
            icon: Icon(
              themeMode == ThemeMode.dark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
              size: 21,
            ),
            tooltip: 'Toggle Theme',
            onPressed: () {
              ref.read(themeModeProvider.notifier).state =
                  themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
            },
          ),
          IconButton(
            icon: Icon(Icons.favorite_border_rounded, color: accent, size: 22),
            tooltip: 'Favorites',
            onPressed: () => ref.read(activeTabProvider.notifier).state = 1,
          ),
        ],
      ),
    );
  }

  void _showLibrarySheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const _PlaylistsAndHistorySheet(),
    );
  }
}

class _DiscoverTab extends ConsumerStatefulWidget {
  const _DiscoverTab();

  @override
  ConsumerState<_DiscoverTab> createState() => _DiscoverTabState();
}

class _DiscoverTabState extends ConsumerState<_DiscoverTab> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _handleInput(String text) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      ref.read(searchQueryProvider.notifier).state = text.trim();
    });
  }

  @override
  Widget build(BuildContext context) {
    final selectedTag = ref.watch(selectedTagProvider);
    final query = ref.watch(searchQueryProvider);
    final resultsAsync = ref.watch(searchResultsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const accent = Color(0xFFFF4D5A);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: TextField(
            controller: _controller,
            onChanged: _handleInput,
            textInputAction: TextInputAction.search,
            onSubmitted: (v) {
              _debounce?.cancel();
              ref.read(searchQueryProvider.notifier).state = v.trim();
            },
            decoration: InputDecoration(
              hintText: 'Search Hindi, Urdu, Ghazal, Coke Studio...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _controller.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 19),
                      onPressed: () {
                        _controller.clear();
                        ref.read(searchQueryProvider.notifier).state = '';
                        setState(() {});
                      },
                    )
                  : null,
              filled: true,
              fillColor: isDark ? const Color(0xFF181820) : Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: isDark ? const Color(0xFF2D2D3A) : const Color(0xFFE2E8F0),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: isDark ? const Color(0xFF2D2D3A) : const Color(0xFFE2E8F0),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: accent, width: 1.4),
              ),
            ),
          ),
        ),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: kDiscoveryTags.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, idx) {
              final tag = kDiscoveryTags[idx];
              final selected = tag == selectedTag;
              return ChoiceChip(
                label: Text(tag),
                selected: selected,
                selectedColor: accent,
                showCheckmark: false,
                labelStyle: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? Colors.white
                      : isDark
                          ? const Color(0xFFD1D5DB)
                          : const Color(0xFF334155),
                ),
                backgroundColor: isDark ? const Color(0xFF1B1B24) : const Color(0xFFF1F5F9),
                side: BorderSide(
                  color: selected
                      ? accent
                      : isDark
                          ? const Color(0xFF30303E)
                          : const Color(0xFFCBD5E1),
                ),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                onSelected: (_) {
                  ref.read(selectedTagProvider.notifier).state = tag;
                },
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Row(
            children: [
              const Icon(Icons.local_fire_department_rounded, color: accent, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  query.isEmpty
                      ? 'Trending in India & Pakistan'
                      : 'Results for "$query"',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.refresh_rounded, size: 20),
                tooltip: 'Refresh',
                onPressed: () => ref.invalidate(searchResultsProvider),
              ),
            ],
          ),
        ),
        Expanded(
          child: resultsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_rounded, size: 42),
                    const SizedBox(height: 10),
                    Text('Could not load tracks: $err', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => ref.invalidate(searchResultsProvider),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
            data: (tracks) {
              if (tracks.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'No open tracks matched that filter.\nTry searching "ghazal", "sufi", "qawwali", or switching to All Sources.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }
              return RefreshIndicator(
                onRefresh: () async => ref.invalidate(searchResultsProvider),
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                  itemCount: tracks.length,
                  itemBuilder: (context, idx) => _TrackRow(
                    track: tracks[idx],
                    queueContext: tracks,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FavoritesTab extends ConsumerWidget {
  const _FavoritesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favsAsync = ref.watch(favoritesProvider);
    return favsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(child: Text('Failed to load favorites: $err')),
      data: (tracks) {
        if (tracks.isEmpty) {
          return const Center(
            child: Text('No favorite tracks yet.\nTap the heart icon on any track to save it.'),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: tracks.length,
          itemBuilder: (context, idx) => _TrackRow(
            track: tracks[idx],
            queueContext: tracks,
          ),
        );
      },
    );
  }
}

class _DownloadsTab extends ConsumerWidget {
  const _DownloadsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloadsAsync = ref.watch(downloadsProvider);
    return downloadsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(child: Text('Failed to load offline cache: $err')),
      data: (tracks) {
        if (tracks.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No offline cached audio yet.\nOpen the Now Playing sheet or track menu to cache open/archival audio for offline playback.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: tracks.length,
          itemBuilder: (context, idx) => _TrackRow(
            track: tracks[idx],
            queueContext: tracks,
            showDeleteDownload: true,
          ),
        );
      },
    );
  }
}

class _TrackRow extends ConsumerWidget {
  const _TrackRow({
    required this.track,
    required this.queueContext,
    this.showDeleteDownload = false,
  });

  final Track track;
  final List<Track> queueContext;
  final bool showDeleteDownload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(currentTrackProvider).valueOrNull ??
        ref.read(audioHandlerProvider).currentTrack;
    final isPlaying = ref.watch(isPlayingProvider).valueOrNull ?? false;
    final isCurrent = current?.id == track.id;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const accent = Color(0xFFFF4D5A);
    final badgeColor = track.quality == AudioQuality.flac
        ? const Color(0xFF14B8A6)
        : track.quality == AudioQuality.kbps320
            ? accent
            : const Color(0xFFF59E0B);

    final isRtl = containsRtlText(track.title);

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        final handler = ref.read(audioHandlerProvider);
        if (isCurrent) {
          isPlaying ? handler.pause() : handler.play();
        } else {
          handler.playTrack(track, contextQueue: queueContext);
        }
      },
      onLongPress: () => _showTrackMenu(context, ref),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 56,
                height: 56,
                child: track.artworkUrl != null && track.artworkUrl!.isNotEmpty
                    ? Image.network(
                        track.artworkUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _ArtPlaceholder(isDark: isDark),
                      )
                    : _ArtPlaceholder(isDark: isDark),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Directionality(
                    textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
                    child: Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: isCurrent ? accent : null,
                          ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Directionality(
                    textDirection: containsRtlText(track.artist)
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    child: Text(
                      track.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: isDark
                                ? const Color(0xFF9CA3AF)
                                : const Color(0xFF64748B),
                          ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: badgeColor.withOpacity(0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: badgeColor.withOpacity(0.75)),
              ),
              child: Text(
                track.quality.badge,
                style: TextStyle(
                  color: badgeColor,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              track.formattedDuration,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: isDark ? const Color(0xFF9CA3AF) : const Color(0xFF64748B),
                  ),
            ),
            const SizedBox(width: 6),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(
                showDeleteDownload
                    ? Icons.delete_outline_rounded
                    : isCurrent && isPlaying
                        ? Icons.pause_circle_outline_rounded
                        : Icons.play_circle_outline_rounded,
                color: isCurrent ? accent : null,
                size: 28,
              ),
              onPressed: () {
                if (showDeleteDownload) {
                  ref.read(downloadsProvider.notifier).remove(track.id);
                  return;
                }
                final handler = ref.read(audioHandlerProvider);
                if (isCurrent) {
                  isPlaying ? handler.pause() : handler.play();
                } else {
                  handler.playTrack(track, contextQueue: queueContext);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showTrackMenu(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.playlist_play_rounded),
              title: const Text('Play Next'),
              onTap: () {
                ref.read(audioHandlerProvider).enqueueNext(track);
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              leading: const Icon(Icons.favorite_border_rounded),
              title: const Text('Toggle Favorite'),
              onTap: () {
                ref.read(favoritesProvider.notifier).toggle(track);
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              leading: const Icon(Icons.download_for_offline_outlined),
              title: const Text('Cache for Offline Playback'),
              onTap: () {
                Navigator.pop(ctx);
                ref.read(downloadsProvider.notifier).cacheTrack(track).then(
                  (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Cached "${track.title}" offline.')),
                      );
                    }
                  },
                  onError: (Object err) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Download failed: $err')),
                      );
                    }
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistsAndHistorySheet extends ConsumerWidget {
  const _PlaylistsAndHistorySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(historyProvider);
    final playlistsAsync = ref.watch(playlistsProvider);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        shrinkWrap: true,
        children: [
          Row(
            children: [
              Text(
                'Playlists',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              TextButton.icon(
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('New'),
                onPressed: () async {
                  final ctrl = TextEditingController();
                  final name = await showDialog<String>(
                    context: context,
                    builder: (dlg) => AlertDialog(
                      title: const Text('New Playlist'),
                      content: TextField(
                        controller: ctrl,
                        autofocus: true,
                        decoration: const InputDecoration(hintText: 'Ghazal Nights'),
                      ),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(dlg), child: const Text('Cancel')),
                        FilledButton(
                          onPressed: () => Navigator.pop(dlg, ctrl.text.trim()),
                          child: const Text('Create'),
                        ),
                      ],
                    ),
                  );
                  if (name != null && name.isNotEmpty) {
                    await ref.read(playlistsProvider.notifier).create(name);
                  }
                },
              ),
            ],
          ),
          playlistsAsync.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text('Error: $e'),
            data: (lists) => lists.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('No playlists yet.'),
                  )
                : Column(
                    children: lists
                        .map(
                          (pl) => ListTile(
                            leading: const Icon(Icons.queue_music_rounded),
                            title: Text(pl.name),
                            subtitle: Text('${pl.trackCount} track(s)'),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline_rounded),
                              onPressed: () =>
                                  ref.read(playlistsProvider.notifier).delete(pl.id),
                            ),
                          ),
                        )
                        .toList(),
                  ),
          ),
          const Divider(height: 24),
          Row(
            children: [
              Text(
                'Recently Played',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => ref.read(historyProvider.notifier).clear(),
                child: const Text('Clear'),
              ),
            ],
          ),
          historyAsync.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text('Error: $e'),
            data: (tracks) => tracks.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Your listening history will appear here.'),
                  )
                : Column(
                    children: tracks
                        .take(10)
                        .map(
                          (t) => ListTile(
                            dense: true,
                            leading: const Icon(Icons.history_rounded),
                            title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${t.artist} • ${t.quality.badge}'),
                            onTap: () {
                              ref
                                  .read(audioHandlerProvider)
                                  .playTrack(t, contextQueue: tracks);
                              Navigator.pop(context);
                            },
                          ),
                        )
                        .toList(),
                  ),
          ),
        ],
      ),
    );
  }
}

class _ArtPlaceholder extends StatelessWidget {
  const _ArtPlaceholder({required this.isDark});
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: isDark ? const Color(0xFF262632) : const Color(0xFFE2E8F0),
      child: const Icon(Icons.music_note_rounded, color: Color(0xFFFF4D5A)),
    );
  }
}
