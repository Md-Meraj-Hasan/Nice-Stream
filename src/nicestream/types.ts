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
  archiveIdentifier?: string;
  archiveFileCount?: number;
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
  'Pakistani Ghazal',
  'Ghazal',
  'Qawwali',
  'Sufi',
  'Bollywood',
  'Hindi',
  'Urdu',
  'Punjabi',
  'Classical',
  '320k',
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

// Strictly spelling/typo fixes only — NEVER replace artist names or genre words.
const TYPO_MAP: Record<string, string> = {
  gazal: 'ghazal',
  gazals: 'ghazal',
  gajal: 'ghazal',
  ghazals: 'ghazal',
  ghazl: 'ghazal',
  qawali: 'qawwali',
  qawalli: 'qawwali',
  kawali: 'qawwali',
  qawwalis: 'qawwali',
  sufiyana: 'sufi',
  sufiana: 'sufi',
  punjbi: 'punjabi',
  bolywood: 'bollywood',
  bollywod: 'bollywood',
  pakisani: 'pakistani',
  pakstani: 'pakistani',
};

const STOP_WORDS = new Set([
  'the',
  'and',
  'for',
  'with',
  'song',
  'songs',
  'music',
  'mp3',
  'audio',
  'full',
  'new',
  'all',
  'best',
  'movie',
  'movies',
  'download',
]);

export function cleanTrackTitle(raw: string): string {
  let text = raw;
  try {
    if (/%[0-9A-Fa-f]{2}/.test(text)) text = decodeURIComponent(text);
  } catch {
    // Keep original if malformed URI sequence.
  }
  return text
    .replace(/\(?\s*MP3[_\s-]*\d+\s*K(?:bps)?\s*\)?/gi, '')
    .replace(/\(\s*\d{2,3}\s*k\s*\)/gi, '')
    .replace(/\(\s*\d{3,4}p\s*\)/gi, '')
    .replace(/_{2,}/g, ' ')
    .replace(/_/g, ' ')
    .replace(/\s*\|\s*/g, ' · ')
    .replace(/\s{2,}/g, ' ')
    .trim();
}

export function normalizeSearchQuery(raw: string): string {
  const tokens = raw
    .toLowerCase()
    .trim()
    .replace(/[^\p{L}\p{N}\s]+/gu, ' ')
    .split(/\s+/)
    .filter(Boolean);

  return tokens.map((tok) => TYPO_MAP[tok] ?? tok).join(' ');
}

export function expandSearchTerms(raw: string): string[] {
  const normalized = normalizeSearchQuery(raw);
  const tokens = normalized
    .split(/\s+/)
    .filter((t) => t.length >= 2 && !STOP_WORDS.has(t));
  if (tokens.length > 0) return [...new Set(tokens)];
  return normalized.split(/\s+/).filter((t) => t.length >= 2);
}

export function compactAlphaNum(s: string): string {
  return s.toLowerCase().replace(/[^a-z0-9\u0600-\u06FF\u0900-\u097F]+/g, '');
}

/**
 * Light Roman-Hindi/Urdu phonetic folding so common spelling variants match:
 * e.g. jaane/jane, pyaar/pyar, naa/na, mein/main, dil/dila, tumhein/tumhe.
 */
export function foldRomanHindi(word: string): string {
  return word
    .toLowerCase()
    .replace(/aa+/g, 'a')
    .replace(/ee+/g, 'i')
    .replace(/oo+/g, 'u')
    .replace(/ei/g, 'i')
    .replace(/ai/g, 'e')
    .replace(/au/g, 'o')
    .replace(/ph/g, 'f')
    .replace(/kh/g, 'k')
    .replace(/gh/g, 'g')
    .replace(/bh/g, 'b')
    .replace(/dh/g, 'd')
    .replace(/th/g, 't')
    .replace(/sh/g, 's')
    .replace(/chh/g, 'c')
    .replace(/ch/g, 'c')
    .replace(/([a-z])\1+/g, '$1')
    .replace(/e$/g, '')
    .replace(/n$/g, '');
}

/**
 * Builds a safe, non-nested fuzzy regex for Roman-Hindi / Urdu spelling variants:
 * handles v/w, z/j, q/k, f/ph, s/sh, double letters, and vowel stretches (a/aa, e/ee/i, o/oo/u).
 */
export function buildFuzzyWordRegex(rawWord: string): RegExp | null {
  const w = rawWord.toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 20);
  if (w.length < 3) return null;

  let pattern = '';
  let i = 0;
  while (i < w.length) {
    const ch = w[i];
    const two = w.slice(i, i + 2);
    if (two === 'ph') {
      pattern += '(?:ph|f)';
      i += 2;
    } else if (two === 'ch') {
      pattern += 'ch+';
      i += 2;
    } else if (two === 'sh') {
      pattern += 'sh?';
      i += 2;
    } else if (two === 'kh' || two === 'gh' || two === 'bh' || two === 'dh' || two === 'th') {
      pattern += `${ch}h?`;
      i += 2;
    } else if (ch === 'a' || ch === 'e' || ch === 'i' || ch === 'o' || ch === 'u' || ch === 'y') {
      // Collapse consecutive vowels into a single bounded vowel group (no nested quantifiers).
      while (i < w.length && 'aeiouy'.includes(w[i])) i += 1;
      pattern += ch === 'a' ? '[ae]{1,2}' : ch === 'o' || ch === 'u' ? '[ou]{1,2}' : '[eiy]{1,2}';
    } else if (ch === 'v' || ch === 'w') {
      pattern += '[vw]';
      i += 1;
    } else if (ch === 'z' || ch === 'j') {
      pattern += '[zj]';
      i += 1;
    } else if (ch === 'q' || ch === 'k') {
      pattern += '[qk]';
      i += 1;
    } else if (ch === 'f') {
      pattern += '(?:f|ph)';
      i += 1;
    } else if (ch === 's') {
      pattern += 'sh?';
      i += 1;
    } else {
      // Allow optional h after aspirated stops (b,d,g,k,t,c) or single repeated consonant.
      const prev = w[i - 1];
      if (ch !== prev) pattern += 'bdgkpt'.includes(ch) ? `${ch}h?` : `${ch}+`;
      i += 1;
    }
  }

  // Strictly anchored to word boundaries so "ghazal" never matches "gaza" and "hindi" never matches "hindia".
  return new RegExp(`(^|[^a-z0-9])${pattern}($|[^a-z0-9])`, 'i');
}

function boundedEditDistance(a: string, b: string, maxDist: number): number {
  if (Math.abs(a.length - b.length) > maxDist) return maxDist + 1;
  const dp = new Array<number>(b.length + 1);
  for (let j = 0; j <= b.length; j += 1) dp[j] = j;
  for (let i = 1; i <= a.length; i += 1) {
    let prev = dp[0];
    dp[0] = i;
    let rowMin = dp[0];
    for (let j = 1; j <= b.length; j += 1) {
      const temp = dp[j];
      const cost = a[i - 1] === b[j - 1] ? 0 : 1;
      dp[j] = Math.min(dp[j] + 1, dp[j - 1] + 1, prev + cost);
      prev = temp;
      if (dp[j] < rowMin) rowMin = dp[j];
    }
    if (rowMin > maxDist) return maxDist + 1;
  }
  return dp[b.length];
}

const STRICT_WORD_ONLY = new Set(['hindi', 'urdu', 'ghazal', 'sufi', 'gaza', 'punjab', 'punjabi']);

export function matchesFuzzyTerm(haystack: string, word: string): boolean {
  if (containsWholeWord(haystack, word)) return true;
  if (word.length < 3 || /[^\x00-\x7F]/.test(word)) return false;

  // 1. Safe Roman-Hindi / Urdu regex check (handles v/w, z/j, q/k, f/ph, vowel stretches)
  const fuzzyRe = buildFuzzyWordRegex(word);
  if (fuzzyRe && fuzzyRe.test(haystack)) return true;

  // 2. Phonetic folding check
  const targetFold = foldRomanHindi(word);
  const hayWords = haystack
    .toLowerCase()
    .split(/[^a-z0-9]+/)
    .filter((w) => w.length >= 3);
  if (targetFold.length >= 3 && hayWords.some((hw) => foldRomanHindi(hw) === targetFold)) {
    return true;
  }

  // 3. Guarded typo distance for longer words (same starting letter, never on strict genre tags like "hindi").
  if (!STRICT_WORD_ONLY.has(word.toLowerCase()) && word.length >= 5) {
    const maxDist = word.length >= 8 ? 2 : 1;
    const firstChar = word[0].toLowerCase();
    return hayWords.some(
      (hw) =>
        hw[0] === firstChar &&
        hw.length >= 4 &&
        boundedEditDistance(word.toLowerCase(), hw, maxDist) <= maxDist
    );
  }
  return false;
}

function escapeRegex(s: string): string {
  return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function containsWholeWord(haystack: string, word: string): boolean {
  if (!word) return false;
  if (/[^\x00-\x7F]/.test(word)) {
    return haystack.includes(word);
  }
  const re = new RegExp(`(^|[^a-z0-9])${escapeRegex(word)}($|[^a-z0-9])`, 'i');
  return re.test(haystack);
}

function matchesTermSmart(haystack: string, word: string): boolean {
  return matchesFuzzyTerm(haystack, word);
}

const NOISE_PATTERN =
  /\b(quran|surah|reciter|hadith|tafseer|bayans?|sermon|interview|podcast|uscourts|peace plan|flotzilla|trump|bensound|sholawat)\b/i;

export function isRelevantMusicTrack(track: Track, rawQuery: string): boolean {
  const cleanQ = normalizeSearchQuery(rawQuery);
  const title = cleanTrackTitle(track.title).toLowerCase();
  const artist = track.artist.toLowerCase();
  const tags = track.tags.join(' ').toLowerCase();
  const haystack = `${title} ${artist} ${tags}`;

  // Reject non-music noise unless the user explicitly searched for it.
  if (NOISE_PATTERN.test(haystack) && !NOISE_PATTERN.test(cleanQ)) {
    return false;
  }

  // Reject obvious non-music short clips.
  if (track.durationSeconds > 0 && track.durationSeconds < 25) return false;

  if (!cleanQ) return true;

  // Special handling for Pakistani Ghazal queries so real Pakistani masters match even if "pakistani" isn't in the title.
  if (cleanQ === 'pakistani ghazal' || cleanQ === 'urdu ghazal') {
    return (
      containsWholeWord(haystack, 'ghazal') ||
      containsWholeWord(haystack, 'ghazals') ||
      /(mehdi hassan|ghulam ali|farida khanum|iqbal bano|abida parveen|ahmed rushdi|noor jehan|ataullah|munni begum|habib wali|pakistan)/i.test(
        haystack
      )
    );
  }

  // Exact or spaceless full phrase match catches titles like "TumHiHo" / "LagJaGale" / "ChupkeChupke".
  const compactQ = compactAlphaNum(cleanQ);
  const compactHay = compactAlphaNum(`${title} ${artist}`);
  if (compactQ.length >= 5 && compactHay.includes(compactQ)) {
    return true;
  }

  const terms = expandSearchTerms(cleanQ);
  if (terms.length === 0) return true;

  // Single-word query: allow safe fuzzy regex for artist/song typos (e.g. "arjit" -> "arijit", "ghajal" -> "ghazal")
  // while keeping strict word boundaries so "ghazal" never matches "gaza", "hindi" never matches "hindia", and "kabira" never matches "karina".
  if (terms.length === 1) {
    const term = terms[0];
    return (
      matchesFuzzyTerm(title, term) ||
      matchesFuzzyTerm(artist, term) ||
      matchesFuzzyTerm(tags, term)
    );
  }

  // Multi-word song title: exact phrase OR enough smart/regex/phonetic word matches.
  if (haystack.includes(cleanQ)) return true;
  let hits = 0;
  for (const term of terms) {
    if (matchesTermSmart(haystack, term)) hits += 1;
  }
  const required = Math.min(terms.length, Math.max(2, Math.ceil(terms.length * 0.55)));
  return hits >= required;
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
  const title = cleanTrackTitle(track.title).toLowerCase();
  const artist = track.artist.toLowerCase();
  const tags = track.tags.join(' ').toLowerCase();
  const haystack = `${title} ${artist} ${tags}`;

  let score = 0;

  // MP3 smoothness & bitrate bonus (prefer smooth MP3 up to 320kbps)
  if (track.isMp3 !== false && track.quality !== 'flac') score += 32;
  if (track.bitrateKbps >= 300) score += 20;
  else if (track.bitrateKbps >= 256) score += 16;
  else if (track.bitrateKbps >= 192) score += 12;
  else if (track.bitrateKbps >= 128) score += 8;

  // Popularity signal (log-scaled)
  const pop = (track.playCount || 0) + (track.downloads || 0) + (track.favoriteCount || 0) * 6;
  if (pop > 0) score += Math.min(24, Math.log10(pop + 1) * 5.8);

  if (track.durationSeconds >= 90 && track.durationSeconds <= 1200) score += 8;

  const cleanQ = normalizeSearchQuery(query);
  if (!cleanQ) {
    if (
      /(ghazal|sufi|qawwali|hindi|urdu|punjabi|classical|hindustani|bollywood|mehdi hassan|ghulam ali|farida khanum|nusrat|jagjit)/i.test(
        haystack
      )
    ) {
      score += 20;
    }
    return score;
  }

  const compactQ = compactAlphaNum(cleanQ);
  const compactTitle = compactAlphaNum(title);
  const terms = expandSearchTerms(cleanQ);
  if (title === cleanQ) score += 180;
  else if (title.startsWith(cleanQ)) score += 120;
  else if (title.includes(cleanQ)) score += 95;
  else if (compactQ.length >= 5 && compactTitle.includes(compactQ)) score += 85;
  else if (artist.includes(cleanQ)) score += 65;

  let matchedCount = 0;
  for (const term of terms) {
    if (containsWholeWord(title, term)) {
      score += 40;
      matchedCount += 1;
    } else if (matchesTermSmart(title, term)) {
      score += 28;
      matchedCount += 1;
    } else if (containsWholeWord(artist, term)) {
      score += 26;
      matchedCount += 1;
    } else if (matchesTermSmart(tags, term)) {
      score += 10;
      matchedCount += 1;
    }
  }

  if (terms.length > 1 && matchedCount >= terms.length) score += 45;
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
