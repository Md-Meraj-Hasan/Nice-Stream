import {
  cleanTrackTitle,
  isRelevantMusicTrack,
  normalizeSearchQuery,
  rankTracksForSearch,
  Track,
} from './types';

const DEFAULT_AUDIUS_BASE = 'https://api.audius.co';
const APP_NAME = 'NiceStream';

let cachedHost: string | null = null;

async function fetchWithTimeout(
  url: string,
  timeoutMs = 9000,
  externalSignal?: AbortSignal
): Promise<Response> {
  const controller = new AbortController();
  const timer = window.setTimeout(() => controller.abort(), timeoutMs);
  const onAbort = () => controller.abort();
  if (externalSignal) {
    if (externalSignal.aborted) {
      window.clearTimeout(timer);
      throw new DOMException('Aborted', 'AbortError');
    }
    externalSignal.addEventListener('abort', onAbort, { once: true });
  }
  try {
    return await fetch(url, {
      signal: controller.signal,
      headers: { Accept: 'application/json' },
    });
  } finally {
    window.clearTimeout(timer);
    if (externalSignal) externalSignal.removeEventListener('abort', onAbort);
  }
}

async function resolveAudiusHost(signal?: AbortSignal): Promise<string> {
  if (cachedHost) return cachedHost;
  try {
    const res = await fetchWithTimeout(DEFAULT_AUDIUS_BASE, 5500, signal);
    if (res.ok) {
      const json = (await res.json()) as { data?: unknown };
      if (Array.isArray(json.data)) {
        const host = json.data
          .map((item) => String(item || '').trim())
          .find((h) => h.startsWith('https://'));
        if (host) {
          cachedHost = host.replace(/\/+$/, '');
          return cachedHost;
        }
      }
    }
  } catch {
    // Fall back to default public gateway.
  }
  return DEFAULT_AUDIUS_BASE;
}

function parseAudiusTracks(payload: unknown, apiBase: string): Track[] {
  if (!payload || typeof payload !== 'object') return [];
  const data = (payload as { data?: unknown }).data;
  if (!Array.isArray(data)) return [];
  const base = apiBase.replace(/\/+$/, '');
  const tracks: Track[] = [];

  for (const raw of data) {
    if (!raw || typeof raw !== 'object') continue;
    const item = raw as Record<string, unknown>;
    const id = String(item.id || '').trim();
    const rawTitle = String(item.title || '').trim();
    if (!id || !rawTitle) continue;
    if (item.is_streamable === false) continue;

    const title = cleanTrackTitle(rawTitle);
    const user = (item.user && typeof item.user === 'object'
      ? item.user
      : {}) as Record<string, unknown>;
    const artist = String(user.name || user.handle || 'Independent Artist').trim();

    const artwork = (item.artwork && typeof item.artwork === 'object'
      ? item.artwork
      : {}) as Record<string, unknown>;
    const artworkUrl = String(
      artwork['480x480'] || artwork['150x150'] || artwork['1000x1000'] || ''
    ).trim();

    const tags: string[] = [];
    if (typeof item.genre === 'string' && item.genre.trim()) tags.push(item.genre.trim());
    if (typeof item.mood === 'string' && item.mood.trim()) tags.push(item.mood.trim());
    if (typeof item.tags === 'string' && item.tags.trim()) {
      for (const t of item.tags.split(',')) {
        const clean = t.trim();
        if (clean && !tags.includes(clean)) tags.push(clean);
      }
    }

    const encodedId = encodeURIComponent(id);
    const streamUrl = `${base}/v1/tracks/${encodedId}/stream?app_name=${APP_NAME}`;
    const fallbackStreamUrl =
      base !== DEFAULT_AUDIUS_BASE
        ? `${DEFAULT_AUDIUS_BASE}/v1/tracks/${encodedId}/stream?app_name=${APP_NAME}`
        : undefined;

    const playCount = typeof item.play_count === 'number' ? item.play_count : 0;
    const favoriteCount = typeof item.favorite_count === 'number' ? item.favorite_count : 0;

    tracks.push({
      id: `audius:${id}`,
      title,
      artist,
      source: 'audius',
      streamUrl,
      fallbackStreamUrl,
      artworkUrl: artworkUrl || undefined,
      durationSeconds: typeof item.duration === 'number' ? Math.round(item.duration) : 0,
      quality: 'kbps320',
      bitrateKbps: 320,
      formatLabel: 'MP3 320k',
      tags: tags.slice(0, 6),
      license: typeof item.license === 'string' ? item.license : 'Audius Open MP3',
      playCount,
      favoriteCount,
      isMp3: true,
    });
  }

  return tracks;
}

async function fetchAudiusQuery(
  base: string,
  q: string,
  limit: number,
  signal?: AbortSignal
): Promise<Track[]> {
  const url = `${base}/v1/tracks/search?query=${encodeURIComponent(q)}&app_name=${APP_NAME}&limit=${limit}`;
  const res = await fetchWithTimeout(url, 9500, signal);
  if (!res.ok) {
    if (base !== DEFAULT_AUDIUS_BASE) {
      cachedHost = null;
      const retry = await fetchWithTimeout(
        `${DEFAULT_AUDIUS_BASE}/v1/tracks/search?query=${encodeURIComponent(q)}&app_name=${APP_NAME}&limit=${limit}`,
        9500,
        signal
      );
      if (retry.ok) return parseAudiusTracks(await retry.json(), DEFAULT_AUDIUS_BASE);
    }
    throw new Error(`Audius HTTP ${res.status}`);
  }
  return parseAudiusTracks(await res.json(), base);
}

export async function searchAudiusTracks(
  query: string,
  tag?: string,
  limit = 24,
  signal?: AbortSignal
): Promise<Track[]> {
  const base = await resolveAudiusHost(signal);
  const normalizedQ = normalizeSearchQuery(query);
  const cleanTag =
    tag && tag !== 'All' && tag !== 'Archive' && tag !== '320k' ? tag.trim() : '';

  // When user types a specific song title, search strictly for that title instead
  // of locking it to the previously selected genre chip.
  const effectiveFilter = normalizedQ || cleanTag;
  const lowerEffective = effectiveFilter.toLowerCase();

  let queryBatch: string[];
  if (!normalizedQ && !cleanTag) {
    queryBatch = ['qawwali', 'bollywood', 'mehdi hassan', 'punjabi'];
  } else if (lowerEffective === 'pakistani ghazal' || lowerEffective === 'urdu ghazal') {
    queryBatch = ['mehdi hassan', 'ghulam ali', 'farida khanum', 'urdu ghazal'];
  } else if (lowerEffective === 'ghazal') {
    queryBatch = ['urdu ghazal', 'jagjit singh', 'mehdi hassan', 'ghulam ali'];
  } else if (normalizedQ) {
    queryBatch = [normalizedQ];
  } else {
    queryBatch = [cleanTag];
  }

  const perQuery = queryBatch.length > 1 ? Math.max(10, Math.ceil(limit / 2)) : Math.max(limit, 30);
  const settled = await Promise.allSettled(
    queryBatch.map((q) => fetchAudiusQuery(base, q, perQuery, signal))
  );

  const seen = new Set<string>();
  const combined: Track[] = [];
  let firstError: unknown = null;

  for (const r of settled) {
    if (r.status === 'fulfilled') {
      for (const track of r.value) {
        if (seen.has(track.id)) continue;
        if (!isRelevantMusicTrack(track, effectiveFilter)) continue;
        seen.add(track.id);
        combined.push(track);
      }
    } else if (!firstError) {
      firstError = r.reason;
    }
  }

  // Fallback for multi-word Roman-Hindi song titles (e.g. "aaj jaane ki zid" -> "aaj jaane" or "lag ja gale" -> "lagjagale").
  const words = normalizedQ.split(/\s+/).filter((w) => w.length >= 2);
  if (combined.length < 3 && words.length >= 2 && !signal?.aborted) {
    const fallbackQueries = [words.slice(0, 2).join(' '), words.join('')].filter(
      (fq, idx, arr) => fq !== normalizedQ && arr.indexOf(fq) === idx
    );
    const fbSettled = await Promise.allSettled(
      fallbackQueries.map((fq) => fetchAudiusQuery(base, fq, 20, signal))
    );
    for (const r of fbSettled) {
      if (r.status === 'fulfilled') {
        for (const track of r.value) {
          if (seen.has(track.id)) continue;
          if (!isRelevantMusicTrack(track, effectiveFilter)) continue;
          seen.add(track.id);
          combined.push(track);
        }
      }
    }
  }

  if (combined.length === 0 && firstError && !signal?.aborted) {
    throw firstError instanceof Error ? firstError : new Error('Audius search failed');
  }

  return rankTracksForSearch(combined, effectiveFilter);
}
