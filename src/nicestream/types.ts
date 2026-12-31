export type TrackSource = 'audius' | 'archive' | 'jamendo';

export type AudioQuality = 'flac' | 'kbps320' | 'kbps128' | 'unknown';

export type SourceFilter = 'all' | 'audius' | 'archive';

export interface Track {
  id: string;
  title: string;
  artist: string;
  source: TrackSource;
  streamUrl: string;
  fallbackStreamUrl?: string;
  artworkUrl?: string;
  durationSeconds: number;
  quality: AudioQuality;
  bitrateKbps: number;
  formatLabel: string;
  tags: string[];
  license?: string;
  playCount?: number;
  favoriteCount?: number;
  downloads?: number;
  isMp3?: boolean;
  addedAtMs?: number;
  cachedSizeBytes?: number;
}

export interface Playlist {
  id: string;
  name: string;
  createdAtMs: number;
  tracks: Track[];
}

export const DISCOVERY_TAGS = [
  'All',
  '320k',
  'Ghazal',
  'Sufi',
  'Qawwali',
  'Hindi',
  'Urdu',
  'Punjabi',
  'Coke Studio',
  'Classical',
  'Indie',
  'Archive',
  'Instrumental',
] as const;

export type DiscoveryTag = (typeof DISCOVERY_TAGS)[number];

export function qualityRank(q: AudioQuality): number {
  switch (q) {
    case 'kbps320':
      return 3;
    case 'kbps128':
      return 2;
    case 'flac':
      return 1;
    default:
      return 0;
  }
}

export function qualityBadge(q: AudioQuality, bitrateKbps?: number): string {
  if (q === 'kbps320') {
    if (bitrateKbps && bitrateKbps >= 256 && bitrateKbps < 300) return `${bitrateKbps}k`;
    return '320k';
  }
  if (q === 'kbps128') {
    if (bitrateKbps && bitrateKbps >= 160 && bitrateKbps < 256) return `${bitrateKbps}k`;
    return '128k';
  }
  if (q === 'flac') return 'FLAC';
  return 'MP3';
}

export function sourceLabel(source: TrackSource): string {
  switch (source) {
    case 'audius':
      return 'Audius';
    case 'archive':
      return 'Internet Archive';
    case 'jamendo':
      return 'Jamendo CC';
  }
}

const SPELLING_MAP: Record<string, string[]> = {
  gazal: ['ghazal'],
  gazals: ['ghazal'],
  gajal: ['ghazal'],
  ghazals: ['ghazal'],
  qawali: ['qawwali'],
  qawalli: ['qawwali'],
  kawali: ['qawwali'],
  qawwalis: ['qawwali'],
  sufiyana: ['sufi'],
  sufiana: ['sufi'],
  kalam: ['sufi', 'qawwali'],
  naat: ['urdu', 'naat'],
  hamd: ['urdu', 'hamd'],
  punjbi: ['punjabi'],
  hindustani: ['classical', 'hindustani'],
  raga: ['classical', 'raag'],
  raag: ['classical', 'raga'],
  ghazl: ['ghazal'],
  nusrat: ['qawwali', 'nusrat'],
  jagjit: ['ghazal', 'jagjit'],
  mehdi: ['ghazal', 'mehdi'],
};

export function normalizeSearchQuery(raw: string): string {
  const tokens = raw
    .toLowerCase()
    .trim()
    .replace(/[^\p{L}\p{N}\s]+/gu, ' ')
    .split(/\s+/)
    .filter(Boolean);

  const normalized = tokens.map((tok) => {
    const mapped = SPELLING_MAP[tok];
    return mapped ? mapped[0] : tok;
  });
  return normalized.join(' ');
}

export function expandSearchTerms(raw: string): string[] {
  const tokens = raw
    .toLowerCase()
    .trim()
    .replace(/[^\p{L}\p{N}\s]+/gu, ' ')
    .split(/\s+/)
    .filter((t) => t.length >= 2);
  const out = new Set<string>();
  for (const tok of tokens) {
    out.add(tok);
    const mapped = SPELLING_MAP[tok];
    if (mapped) {
      for (const m of mapped) out.add(m);
    }
  }
  return [...out];
}

export function sortTracksByQuality(tracks: Track[]): Track[] {
  return [...tracks].sort((a, b) => {
    const mp3Diff = Number(b.isMp3 !== false) - Number(a.isMp3 !== false);
    if (mp3Diff !== 0) return mp3Diff;
    const rankDiff = qualityRank(b.quality) - qualityRank(a.quality);
    if (rankDiff !== 0) return rankDiff;
    const brDiff = b.bitrateKbps - a.bitrateKbps;
    if (brDiff !== 0) return brDiff;
    const popA = (a.playCount || 0) + (a.downloads || 0) + (a.favoriteCount || 0) * 5;
    const popB = (b.playCount || 0) + (b.downloads || 0) + (b.favoriteCount || 0) * 5;
    if (popB !== popA) return popB - popA;
    return a.title.toLowerCase().localeCompare(b.title.toLowerCase());
  });
}

function trackRelevanceScore(track: Track, query: string): number {
  const title = track.title.toLowerCase();
  const artist = track.artist.toLowerCase();
  const tags = track.tags.join(' ').toLowerCase();
  const haystack = `${title} ${artist} ${tags}`;

  let score = 0;

  // MP3 smoothness & bitrate bonus (prefer smooth MP3 up to 320kbps)
  if (track.isMp3 !== false && track.quality !== 'flac') score += 45;
  if (track.bitrateKbps >= 300) score += 26;
  else if (track.bitrateKbps >= 256) score += 21;
  else if (track.bitrateKbps >= 192) score += 16;
  else if (track.bitrateKbps >= 128) score += 10;

  // Popularity signal (log-scaled so viral tracks rank above low-quality uploads)
  const pop = (track.playCount || 0) + (track.downloads || 0) + (track.favoriteCount || 0) * 6;
  if (pop > 0) score += Math.min(32, Math.log10(pop + 1) * 7.5);

  // Duration sanity (avoid tiny clips / broken 5-second entries)
  if (track.durationSeconds >= 90 && track.durationSeconds <= 900) score += 8;
  else if (track.durationSeconds > 0 && track.durationSeconds < 30) score -= 25;

  const cleanQ = normalizeSearchQuery(query);
  if (!cleanQ) {
    // Boost core India/Pakistan genres when browsing Home
    if (/(ghazal|sufi|qawwali|hindi|urdu|punjabi|classical|hindustani|bollywood|coke studio)/i.test(haystack)) {
      score += 18;
    }
    return score;
  }

  const terms = expandSearchTerms(query);
  if (title === cleanQ) score += 120;
  else if (title.startsWith(cleanQ)) score += 75;
  else if (title.includes(cleanQ)) score += 55;
  else if (artist.includes(cleanQ)) score += 45;
  else if (haystack.includes(cleanQ)) score += 25;

  let matchedCount = 0;
  for (const term of terms) {
    if (title.includes(term)) {
      score += 24;
      matchedCount += 1;
    } else if (artist.includes(term)) {
      score += 16;
      matchedCount += 1;
    } else if (tags.includes(term)) {
      score += 10;
      matchedCount += 1;
    }
  }

  if (terms.length > 1 && matchedCount >= terms.length) score += 22;
  return score;
}

export function rankTracksForSearch(tracks: Track[], query: string): Track[] {
  return [...tracks].sort((a, b) => {
    const scoreDiff = trackRelevanceScore(b, query) - trackRelevanceScore(a, query);
    if (Math.abs(scoreDiff) > 0.01) return scoreDiff;
    return b.bitrateKbps - a.bitrateKbps;
  });
}

const RTL_PATTERN = /[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]/;

export function containsRtlText(text: string): boolean {
  return RTL_PATTERN.test(text);
}

export function formatDuration(totalSeconds: number): string {
  if (!Number.isFinite(totalSeconds) || totalSeconds <= 0) return '--:--';
  const secs = Math.floor(totalSeconds);
  const hours = Math.floor(secs / 3600);
  const minutes = Math.floor((secs % 3600) / 60);
  const rem = secs % 60;
  const mm = String(minutes).padStart(2, '0');
  const ss = String(rem).padStart(2, '0');
  return hours > 0 ? `${hours}:${mm}:${ss}` : `${mm}:${ss}`;
}

export function formatBytes(bytes?: number): string {
  if (!bytes || bytes <= 0) return '';
  if (bytes < 1024 * 1024) return `${Math.round(bytes / 1024)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}
