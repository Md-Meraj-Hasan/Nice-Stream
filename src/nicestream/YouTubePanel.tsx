import React, { useCallback, useEffect, useRef, useState } from 'react';
import {
  ExternalLink,
  Pause,
  Play,
  RefreshCw,
  Search,
  SkipBack,
  SkipForward,
  Video,
  X,
} from 'lucide-react';
import { containsRtlText, formatDuration } from './types';
import {
  buildYouTubeEmbedUrl,
  formatViewCount,
  searchYouTubeMusic,
  YOUTUBE_PRESETS,
  YouTubeTrackItem,
} from './youtubeClient';

interface YouTubePanelProps {
  isDark: boolean;
  phonePreview: boolean;
  activeVideo: YouTubeTrackItem | null;
  onSelectVideo: (video: YouTubeTrackItem | null) => void;
}

export default function YouTubePanel({
  isDark,
  phonePreview,
  activeVideo,
  onSelectVideo,
}: YouTubePanelProps) {
  const [searchInput, setSearchInput] = useState('');
  const [debouncedQuery, setDebouncedQuery] = useState('Bollywood Hits');
  const [items, setItems] = useState<YouTubeTrackItem[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [configured, setConfigured] = useState<boolean>(true);
  const [statusMessage, setStatusMessage] = useState<string | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);

  const reqIdRef = useRef(0);
  const abortRef = useRef<AbortController | null>(null);

  useEffect(() => {
    const timer = window.setTimeout(() => {
      const next = searchInput.trim();
      if (next) setDebouncedQuery(next);
    }, 450);
    return () => window.clearTimeout(timer);
  }, [searchInput]);

  const loadVideos = useCallback(async () => {
    abortRef.current?.abort();
    const controller = new AbortController();
    abortRef.current = controller;
    const myId = ++reqIdRef.current;

    setIsLoading(true);
    setErrorMessage(null);
    setStatusMessage(null);

    try {
      const data = await searchYouTubeMusic(debouncedQuery, 16, controller.signal);
      if (myId !== reqIdRef.current || controller.signal.aborted) return;
      setConfigured(data.configured);
      setItems(data.items);
      if (!data.configured) {
        setStatusMessage(
          data.message || 'Add YOUTUBE_API_KEY in Settings > Secrets to enable official YouTube search.'
        );
      }
    } catch (err) {
      if (myId !== reqIdRef.current || controller.signal.aborted) return;
      if (err instanceof DOMException && err.name === 'AbortError') return;
      setErrorMessage(err instanceof Error ? err.message : 'Could not search YouTube right now.');
    } finally {
      if (myId === reqIdRef.current && !controller.signal.aborted) {
        setIsLoading(false);
      }
    }
  }, [debouncedQuery]);

  useEffect(() => {
    void loadVideos();
    return () => {
      abortRef.current?.abort();
    };
  }, [loadVideos]);

  const activeIdx = activeVideo
    ? items.findIndex((item) => item.videoId === activeVideo.videoId)
    : -1;

  const handlePrev = () => {
    if (items.length === 0) return;
    const nextIdx = activeIdx > 0 ? activeIdx - 1 : items.length - 1;
    onSelectVideo(items[nextIdx]);
  };

  const handleNext = () => {
    if (items.length === 0) return;
    const nextIdx = activeIdx >= 0 && activeIdx + 1 < items.length ? activeIdx + 1 : 0;
    onSelectVideo(items[nextIdx]);
  };

  const embedUrl = activeVideo ? buildYouTubeEmbedUrl(activeVideo.videoId) : '';

  return (
    <section className="min-w-0">
      {/* Search Bar */}
      <div className="relative">
        <Search className="h-4 w-4 absolute left-3.5 top-1/2 -translate-y-1/2 text-slate-400 pointer-events-none" />
        <input
          type="search"
          value={searchInput}
          onChange={(e) => setSearchInput(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === 'Enter') {
              const q = searchInput.trim();
              if (q) setDebouncedQuery(q);
            }
          }}
          placeholder="Search Bollywood songs, Arijit, Mehdi Hassan, Coke Studio..."
          className={`w-full h-11 pl-10 pr-10 text-sm rounded-xl border outline-none transition-colors ${
            isDark
              ? 'bg-[#16161f] border-[#292935] text-white placeholder:text-slate-500 focus:border-[#ff4d5a]'
              : 'bg-white border-slate-300 text-slate-900 placeholder:text-slate-400 focus:border-[#ff4d5a]'
          }`}
        />
        {searchInput && (
          <button
            type="button"
            onClick={() => {
              setSearchInput('');
              setDebouncedQuery('Bollywood Hits');
            }}
            aria-label="Clear YouTube search"
            className="h-7 w-7 absolute right-2 top-1/2 -translate-y-1/2 flex items-center justify-center rounded-md text-slate-400 hover:text-slate-200 cursor-pointer"
          >
            <X className="h-4 w-4" />
          </button>
        )}
      </div>

      {/* Quick Presets */}
      <div className="mt-3 flex items-center gap-2 overflow-x-auto no-scrollbar pb-1">
        {YOUTUBE_PRESETS.map((preset) => {
          const active = debouncedQuery.toLowerCase() === preset.toLowerCase();
          return (
            <button
              key={preset}
              type="button"
              onClick={() => {
                setSearchInput(preset);
                setDebouncedQuery(preset);
              }}
              className={`px-3.5 py-1.5 text-xs font-medium rounded-lg border whitespace-nowrap shrink-0 transition-colors cursor-pointer ${
                active
                  ? 'bg-[#ff4d5a] border-[#ff4d5a] text-white'
                  : isDark
                    ? 'bg-[#171720] border-[#2c2c38] text-slate-300 hover:border-slate-500'
                    : 'bg-white border-slate-200 text-slate-700 hover:border-slate-400'
              }`}
            >
              {preset}
            </button>
          );
        })}
      </div>

      {/* Visible Official YouTube Embed Player */}
      {activeVideo && embedUrl && (
        <div
          className={`mt-4 rounded-2xl border overflow-hidden ${
            isDark ? 'bg-[#14141d] border-[#292938]' : 'bg-white border-slate-200 shadow-sm'
          }`}
        >
          <div className="w-full aspect-video bg-black">
            <iframe
              key={activeVideo.videoId}
              src={embedUrl}
              title={activeVideo.title}
              className="w-full h-full border-0"
              allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share"
              referrerPolicy="strict-origin-when-cross-origin"
              allowFullScreen
            />
          </div>
          <div className="p-3 sm:p-3.5 flex items-center gap-3">
            <div className="min-w-0 flex-1">
              <p
                dir={containsRtlText(activeVideo.title) ? 'rtl' : 'ltr'}
                className="text-sm font-semibold truncate"
              >
                {activeVideo.title}
              </p>
              <p className="text-xs text-slate-500 dark:text-slate-400 truncate">
                {activeVideo.channelTitle} · Official YouTube Stream
              </p>
            </div>
            <div className="flex items-center gap-1 shrink-0">
              <button
                type="button"
                onClick={handlePrev}
                aria-label="Previous video"
                className="h-8 w-8 rounded-full flex items-center justify-center hover:bg-black/5 dark:hover:bg-white/10 cursor-pointer"
              >
                <SkipBack className="h-4 w-4 fill-current" />
              </button>
              <button
                type="button"
                onClick={handleNext}
                aria-label="Next video"
                className="h-8 w-8 rounded-full flex items-center justify-center hover:bg-black/5 dark:hover:bg-white/10 cursor-pointer"
              >
                <SkipForward className="h-4 w-4 fill-current" />
              </button>
              <a
                href={`https://www.youtube.com/watch?v=${activeVideo.videoId}`}
                target="_blank"
                rel="noopener noreferrer"
                aria-label="Open on YouTube"
                title="Open on YouTube"
                className="h-8 w-8 rounded-full flex items-center justify-center text-slate-500 hover:text-[#ff4d5a]"
              >
                <ExternalLink className="h-4 w-4" />
              </a>
              <button
                type="button"
                onClick={() => onSelectVideo(null)}
                aria-label="Close YouTube player"
                className="h-8 w-8 rounded-full flex items-center justify-center text-slate-500 hover:text-[#ff4d5a] cursor-pointer"
              >
                <X className="h-4 w-4" />
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Heading */}
      <div className="mt-5 mb-3 flex items-center justify-between gap-2">
        <div className="flex items-center gap-2 min-w-0">
          <Video className="h-5 w-5 text-[#ff4d5a] shrink-0" />
          <h1 className="text-lg sm:text-xl font-bold tracking-tight truncate">
            YouTube · {debouncedQuery}
          </h1>
        </div>
        <button
          type="button"
          onClick={() => void loadVideos()}
          aria-label="Refresh YouTube results"
          className="h-8 px-2.5 rounded-lg flex items-center gap-1.5 text-xs font-medium text-slate-500 hover:text-slate-900 dark:text-slate-400 dark:hover:text-white cursor-pointer"
        >
          <RefreshCw className={`h-3.5 w-3.5 ${isLoading ? 'animate-spin' : ''}`} />
          <span className="hidden sm:inline">Refresh</span>
        </button>
      </div>

      {/* Results / Empty / Setup State */}
      {isLoading ? (
        <div className="space-y-3 py-2">
          {Array.from({ length: 5 }).map((_, idx) => (
            <div
              key={idx}
              className={`flex items-center gap-3 py-2.5 border-b ${
                isDark ? 'border-[#1d1d27]' : 'border-slate-200/80'
              }`}
            >
              <div className="h-14 w-24 rounded-xl bg-slate-200 dark:bg-[#1e1e28] animate-pulse shrink-0" />
              <div className="flex-1 space-y-2">
                <div className="h-3.5 w-44 rounded bg-slate-200 dark:bg-[#1e1e28] animate-pulse" />
                <div className="h-3 w-32 rounded bg-slate-200 dark:bg-[#1e1e28] animate-pulse" />
              </div>
            </div>
          ))}
        </div>
      ) : !configured ? (
        <div
          className={`rounded-2xl border p-6 text-center space-y-2 ${
            isDark ? 'bg-[#16161f] border-[#292935]' : 'bg-white border-slate-200'
          }`}
        >
          <Video className="h-8 w-8 mx-auto text-[#ff4d5a]" />
          <h2 className="text-base font-bold">Connect YouTube Data API v3</h2>
          <p className="text-xs sm:text-sm text-slate-500 dark:text-slate-400 max-w-md mx-auto leading-relaxed">
            {statusMessage || 'Add your free YouTube Data API v3 key as YOUTUBE_API_KEY in Settings > Secrets.'}{' '}
            Keys remain strictly on the server and playback runs inside the official YouTube embed player (no downloads).
          </p>
        </div>
      ) : errorMessage ? (
        <div
          className={`rounded-xl border p-6 text-center ${
            isDark ? 'bg-[#16161f] border-[#292935]' : 'bg-white border-slate-200'
          }`}
        >
          <p className="text-sm text-slate-500 dark:text-slate-400">{errorMessage}</p>
          <button
            type="button"
            onClick={() => void loadVideos()}
            className="mt-4 px-4 py-2 text-sm font-semibold rounded-lg bg-[#ff4d5a] text-white cursor-pointer"
          >
            Retry Search
          </button>
        </div>
      ) : items.length === 0 ? (
        <div
          className={`rounded-xl border p-8 text-center ${
            isDark ? 'bg-[#16161f] border-[#292935]' : 'bg-white border-slate-200'
          }`}
        >
          <p className="text-sm text-slate-500 dark:text-slate-400">
            No embeddable music videos matched that search.
          </p>
        </div>
      ) : (
        <div className={`divide-y ${isDark ? 'divide-[#1f1f2a]' : 'divide-slate-200'}`}>
          {items.map((item) => {
            const isActive = activeVideo?.videoId === item.videoId;
            const rtlTitle = containsRtlText(item.title);
            const viewsLabel = formatViewCount(item.viewCount);
            return (
              <div
                key={item.videoId}
                className={`flex items-center gap-3 py-3 px-1.5 rounded-lg transition-colors ${
                  isActive ? 'bg-[#ff4d5a]/5' : 'hover:bg-black/[0.02] dark:hover:bg-white/[0.02]'
                }`}
              >
                <button
                  type="button"
                  onClick={() => onSelectVideo(item)}
                  className="flex items-center gap-3 flex-1 min-w-0 text-left cursor-pointer"
                >
                  {item.thumbnailUrl ? (
                    <img
                      src={item.thumbnailUrl}
                      alt={item.title}
                      loading="lazy"
                      className={`${
                        phonePreview ? 'h-12 w-20' : 'h-14 w-24'
                      } rounded-lg object-cover bg-[#1c1c26] shrink-0`}
                    />
                  ) : (
                    <div
                      className={`${
                        phonePreview ? 'h-12 w-20' : 'h-14 w-24'
                      } rounded-lg bg-[#23232e] flex items-center justify-center text-[#ff4d5a] shrink-0`}
                    >
                      <Video className="h-5 w-5" />
                    </div>
                  )}
                  <div className="min-w-0 flex-1">
                    <p
                      dir={rtlTitle ? 'rtl' : 'ltr'}
                      className={`text-[14px] sm:text-[15px] font-semibold line-clamp-2 leading-snug ${
                        isActive ? 'text-[#ff4d5a]' : ''
                      }`}
                    >
                      {item.title}
                    </p>
                    <p className="text-xs text-slate-500 dark:text-slate-400 truncate mt-0.5">
                      {item.channelTitle}
                      {!phonePreview && viewsLabel ? ` · ${viewsLabel}` : ''}
                    </p>
                  </div>
                </button>

                <span className="inline-flex px-1.5 py-0.5 text-[10px] font-semibold rounded border border-red-500/50 bg-red-500/10 text-red-500 shrink-0 font-mono">
                  YT
                </span>

                {item.durationSeconds > 0 && (
                  <span className="text-[11px] sm:text-xs font-mono tabular-nums text-slate-500 dark:text-slate-400 w-10 sm:w-11 text-right shrink-0">
                    {formatDuration(item.durationSeconds)}
                  </span>
                )}

                <button
                  type="button"
                  onClick={() => onSelectVideo(isActive ? null : item)}
                  aria-label={isActive ? `Stop ${item.title}` : `Play ${item.title}`}
                  className={`h-9 w-9 rounded-full border flex items-center justify-center shrink-0 transition-colors cursor-pointer ${
                    isActive
                      ? 'bg-[#ff4d5a] border-[#ff4d5a] text-white'
                      : isDark
                        ? 'border-slate-600 text-slate-200 hover:border-[#ff4d5a] hover:text-[#ff4d5a]'
                        : 'border-slate-300 text-slate-700 hover:border-[#ff4d5a] hover:text-[#ff4d5a]'
                  }`}
                >
                  {isActive ? (
                    <Pause className="h-4 w-4 fill-current" />
                  ) : (
                    <Play className="h-4 w-4 fill-current ml-0.5" />
                  )}
                </button>
              </div>
            );
          })}
        </div>
      )}
    </section>
  );
}
