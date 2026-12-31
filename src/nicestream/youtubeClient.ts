export interface YouTubeTrackItem {
  videoId: string;
  title: string;
  channelTitle: string;
  thumbnailUrl: string;
  publishedAt: string;
  durationSeconds: number;
  viewCount: number;
}

export interface YouTubeSearchResponse {
  configured: boolean;
  items: YouTubeTrackItem[];
  message?: string;
  error?: string;
}

export const YOUTUBE_PRESETS = [
  'Bollywood Hits',
  'Pakistani Ghazal',
  'Arijit Singh',
  'Mehdi Hassan',
  'Ghulam Ali',
  'Nusrat Qawwali',
  'Coke Studio',
  '90s Hindi',
  'Punjabi Hits',
] as const;

const VIDEO_ID_RE = /^[a-zA-Z0-9_-]{11}$/;

export function isValidYouTubeVideoId(id: string): boolean {
  return VIDEO_ID_RE.test(id);
}

export function buildYouTubeEmbedUrl(videoId: string): string {
  if (!isValidYouTubeVideoId(videoId)) return '';
  return `https://www.youtube-nocookie.com/embed/${videoId}?autoplay=1&rel=0&modestbranding=1`;
}

export function formatViewCount(count: number): string {
  if (!Number.isFinite(count) || count <= 0) return '';
  if (count >= 1_000_000_000) return `${(count / 1_000_000_000).toFixed(1)}B views`;
  if (count >= 1_000_000) return `${(count / 1_000_000).toFixed(1)}M views`;
  if (count >= 1_000) return `${Math.round(count / 1_000)}K views`;
  return `${count} views`;
}

export async function searchYouTubeMusic(
  query: string,
  limit = 16,
  signal?: AbortSignal
): Promise<YouTubeSearchResponse> {
  const params = new URLSearchParams();
  params.set('q', query.trim() || 'Bollywood Hindi songs');
  params.set('limit', String(Math.min(Math.max(limit, 1), 20)));

  const res = await fetch(`/api/youtube/search?${params.toString()}`, {
    signal,
    headers: { Accept: 'application/json' },
  });

  const data = (await res.json().catch(() => ({}))) as Partial<YouTubeSearchResponse>;
  if (!res.ok) {
    throw new Error(data.error || `YouTube search HTTP ${res.status}`);
  }

  const safeItems = (Array.isArray(data.items) ? data.items : []).filter((item) =>
    Boolean(item && typeof item.videoId === 'string' && isValidYouTubeVideoId(item.videoId))
  );

  return {
    configured: Boolean(data.configured),
    items: safeItems,
    message: data.message,
    error: data.error,
  };
}
