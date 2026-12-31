import {
  AudioQuality,
  cleanTrackTitle,
  compactAlphaNum,
  foldRomanHindi,
  isRelevantMusicTrack,
  matchesFuzzyTerm,
  normalizeSearchQuery,
  rankTracksForSearch,
  Track,
} from './types';

const ARCHIVE_BASE = 'https://archive.org';

interface ArchiveDoc {
  identifier: string;
  title: string;
  creator: string;
  licenseUrl?: string;
  subjects: string[];
  downloads: number;
}

interface ArchiveCandidate {
  name: string;
  title: string;
  url: string;
  quality: AudioQuality;
  bitrateKbps: number;
  formatLabel: string;
  durationSeconds: number;
  isMp3: boolean;
}

async function fetchWithTimeout(
  url: string,
  timeoutMs = 10000,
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

function buildQuery(query: string, tag?: string): string {
  const cleanQ = normalizeSearchQuery(query).replace(/"/g, '');
  const cleanTag = (tag || '').trim().replace(/"/g, '');
  const skipTags = new Set(['all', 'archive', '320k']);
  const useTag = cleanTag && !skipTags.has(cleanTag.toLowerCase());

  const parts = [
    'mediatype:(audio)',
    '-identifier:(gov.uscourts)',
    '-title:(quran OR interview OR podcast OR lecture OR sermon OR sholawat)',
  ];

  const effectiveLower = (cleanQ || cleanTag).toLowerCase();

  if (!cleanQ && (effectiveLower === 'pakistani ghazal' || effectiveLower === 'urdu ghazal')) {
    parts.push(
      '(title:("mehdi hassan" OR "ghulam ali" OR "farida khanum" OR "iqbal bano" OR "abida parveen" OR "urdu ghazal" OR "pakistani ghazal") OR creator:("mehdi hassan" OR "ghulam ali" OR "farida khanum" OR "iqbal bano"))'
    );
    return parts.join(' AND ');
  }

  // When the user types a specific song title or artist name, search full Archive metadata
  // (title, creator, description, tracklist) so songs inside albums are found too!
  if (cleanQ) {
    const words = cleanQ.split(/\s+/).filter((w) => w.length >= 2);
    if (words.length > 1) {
      parts.push(`("${cleanQ}" OR (${words.join(' AND ')}))`);
    } else {
      parts.push(`(title:("${cleanQ}") OR creator:("${cleanQ}") OR "${cleanQ}")`);
    }
    return parts.join(' AND ');
  }

  if (useTag && cleanTag.toLowerCase() !== 'pakistani ghazal') {
    if (cleanTag.toLowerCase() === 'ghazal') {
      parts.push(
        '(title:(ghazal OR "mehdi hassan" OR "ghulam ali" OR "jagjit singh" OR "farida khanum") OR subject:(ghazal))'
      );
    } else {
      parts.push(`(title:("${cleanTag}") OR subject:("${cleanTag}"))`);
    }
  } else {
    parts.push(
      '(title:("mehdi hassan" OR "ghulam ali" OR "farida khanum" OR "nusrat" OR "jagjit singh" OR "bollywood" OR "ghazal" OR "qawwali"))'
    );
  }

  return parts.join(' AND ');
}

function parseDuration(raw: unknown): number {
  if (raw === null || raw === undefined) return 0;
  const text = String(raw).trim();
  if (!text) return 0;
  const numeric = Number(text);
  if (Number.isFinite(numeric) && numeric >= 0) return Math.round(numeric);
  const parts = text.split(':').map((x) => Number.parseInt(x.trim(), 10) || 0);
  if (parts.length === 2) return parts[0] * 60 + parts[1];
  if (parts.length === 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
  return 0;
}

function parseBitrate(rawBitrate: unknown, format: string, name: string): number {
  const direct = Number.parseInt(String(rawBitrate || ''), 10);
  if (Number.isFinite(direct) && direct > 0) return Math.min(direct, 320);
  const txt = `${format} ${name}`.toLowerCase();
  if (txt.includes('320')) return 320;
  if (txt.includes('256')) return 256;
  if (txt.includes('192') || txt.includes('vbr')) return 192;
  if (txt.includes('128')) return 128;
  if (txt.includes('64')) return 64;
  return 128;
}

function resolveMp3Quality(bitrate: number): AudioQuality {
  if (bitrate >= 256) return 'kbps320';
  return 'kbps128';
}

function readString(value: unknown): string {
  if (Array.isArray(value)) {
    return value
      .map((x) => String(x || '').trim())
      .filter(Boolean)
      .join(', ');
  }
  return String(value || '').trim();
}

function cleanFileLabel(filename: string): string {
  const base = filename.split('/').pop() || filename;
  return cleanTrackTitle(
    base
      .replace(/\.mp3$/i, '')
      .replace(/^\d{1,4}[\s._-]+/, '')
      .replace(/-/g, ' ')
      .replace(/\s*\([^)]*songspk[^)]*\)/gi, '')
      .replace(/\s*\([^)]*pagalworld[^)]*\)/gi, '')
  );
}

function candidateMatchScore(cand: ArchiveCandidate, query: string): number {
  const cleanQ = normalizeSearchQuery(query);
  if (!cleanQ) return 0;
  const hay = `${cand.title} ${cleanFileLabel(cand.name)}`.toLowerCase();
  const compactQ = compactAlphaNum(cleanQ);
  const compactHay = compactAlphaNum(hay);
  let score = 0;

  if (hay.includes(cleanQ)) score += 120;
  if (compactQ.length >= 5 && compactHay.includes(compactQ)) score += 100;

  const words = cleanQ.split(/\s+/).filter((w) => w.length >= 2);
  const hayWords = hay.split(/[^a-z0-9]+/).filter((w) => w.length >= 2);
  for (const w of words) {
    if (hayWords.includes(w)) score += 30;
    else if (matchesFuzzyTerm(hay, w)) score += 24;
    else if (w.length >= 3 && hayWords.some((hw) => foldRomanHindi(hw) === foldRomanHindi(w))) {
      score += 20;
    }
  }
  return score;
}

const COMPILATION_RE =
  /best of|collection|jukebox|evergreen|vintagesense|songs\.pk|flvto|download_|playlist|top \d+|radio ceylon|jaimala/i;

async function resolveDoc(
  doc: ArchiveDoc,
  effectiveQuery: string,
  hasUserQuery: boolean,
  signal?: AbortSignal
): Promise<Track[]> {
  try {
    if (signal?.aborted) return [];
    const res = await fetchWithTimeout(
      `${ARCHIVE_BASE}/metadata/${encodeURIComponent(doc.identifier)}`,
      8500,
      signal
    );
    if (!res.ok) return [];
    const json = (await res.json()) as {
      metadata?: Record<string, unknown>;
      files?: Array<Record<string, unknown>>;
    };
    const files = Array.isArray(json.files) ? json.files : [];
    const candidates: ArchiveCandidate[] = [];

    for (const file of files) {
      const name = String(file.name || '').trim();
      const format = String(file.format || '').trim();
      if (!name) continue;
      const lowerName = name.toLowerCase();
      const lowerFmt = format.toLowerCase();
      if (lowerName.endsWith('.xml') || lowerName.endsWith('_spectrogram.png')) continue;

      const isMp3 = lowerFmt.includes('mp3') || lowerName.endsWith('.mp3');
      if (!isMp3) continue;

      const bitrate = parseBitrate(file.bitrate, format, name);
      if (bitrate < 48) continue;
      const quality = resolveMp3Quality(bitrate);
      const encodedPath = name.split('/').map(encodeURIComponent).join('/');
      const url = `${ARCHIVE_BASE}/download/${encodeURIComponent(doc.identifier)}/${encodedPath}`;
      const formatLabel = `MP3 ${bitrate}k`;
      const rawFileTitle = typeof file.title === 'string' ? file.title.trim() : '';
      const fileTitle =
        rawFileTitle && !/vintagesense\.com|songs\.pk|unknown/i.test(rawFileTitle)
          ? cleanTrackTitle(rawFileTitle)
          : cleanFileLabel(name);

      candidates.push({
        name,
        title: fileTitle || cleanFileLabel(name),
        url,
        quality,
        bitrateKbps: bitrate,
        formatLabel,
        durationSeconds: parseDuration(file.length),
        isMp3: true,
      });
    }

    if (candidates.length === 0) return [];

    const scored = candidates.map((c) => ({
      cand: c,
      match: candidateMatchScore(c, effectiveQuery),
    }));

    scored.sort((a, b) => {
      if (b.match !== a.match) return b.match - a.match;
      const aShort = a.cand.durationSeconds > 0 && a.cand.durationSeconds < 30 ? 1 : 0;
      const bShort = b.cand.durationSeconds > 0 && b.cand.durationSeconds < 30 ? 1 : 0;
      if (aShort !== bShort) return aShort - bShort;
      const brDiff = b.cand.bitrateKbps - a.cand.bitrateKbps;
      if (brDiff !== 0) return brDiff;
      return a.cand.name.toLowerCase().localeCompare(b.cand.name.toLowerCase());
    });

    const meta = json.metadata || {};
    const metaTitle = readString(meta.title) || doc.title || doc.identifier;
    const isCompilation = COMPILATION_RE.test(metaTitle) || candidates.length >= 4;

    // When a user searches a specific song title inside a compilation album,
    // surface up to 2 best matching individual MP3 tracks with their real song titles.
    const picks =
      hasUserQuery && isCompilation
        ? scored.filter((s) => s.match > 0).slice(0, 2)
        : [scored[0]];

    if (picks.length === 0) {
      picks.push(scored[0]);
    }

    const out: Track[] = [];
    for (let i = 0; i < picks.length; i += 1) {
      const { cand: best, match } = picks[i];
      const fallback =
        candidates.length > 1
          ? candidates.find((c) => c.url !== best.url && c.bitrateKbps <= best.bitrateKbps)
          : undefined;

      const useFileTitle =
        (hasUserQuery && match > 0 && best.title.length >= 3) ||
        (isCompilation && best.title.length >= 4);

      const finalTitle = cleanTrackTitle(useFileTitle ? best.title : metaTitle);
      const track: Track = {
        id: `archive:${doc.identifier}${picks.length > 1 || useFileTitle ? `:${i}:${best.name.slice(-18)}` : ''}`,
        title: finalTitle || metaTitle,
        artist: readString(meta.creator) || doc.creator || 'Archival Recording',
        source: 'archive',
        streamUrl: best.url,
        fallbackStreamUrl: !isCompilation ? fallback?.url : undefined,
        artworkUrl: `${ARCHIVE_BASE}/services/img/${encodeURIComponent(doc.identifier)}`,
        durationSeconds: best.durationSeconds,
        quality: best.quality,
        bitrateKbps: best.bitrateKbps,
        formatLabel: best.formatLabel,
        tags: doc.subjects.length > 0 ? doc.subjects : ['Archive', 'MP3'],
        license: readString(meta.licenseurl) || doc.licenseUrl || 'Internet Archive Public MP3',
        downloads: doc.downloads,
        isMp3: true,
      };

      // If the individual track title matched strongly inside the album, always keep it!
      if (match >= 30 || isRelevantMusicTrack(track, effectiveQuery)) {
        out.push(track);
      }
    }

    return out;
  } catch {
    return [];
  }
}

export async function searchArchiveTracks(
  query: string,
  tag?: string,
  rows = 18,
  signal?: AbortSignal
): Promise<Track[]> {
  const hasUserQuery = query.trim().length > 0;
  // Do NOT restrict a specific song-title search with the currently selected genre chip.
  const effectiveTag = hasUserQuery ? undefined : tag;
  const q = buildQuery(query, effectiveTag);
  const params = new URLSearchParams();
  params.set('q', q);
  for (const field of ['identifier', 'title', 'creator', 'subject', 'licenseurl', 'downloads']) {
    params.append('fl[]', field);
  }
  params.append('sort[]', 'downloads desc');
  params.set('rows', String(Math.min(Math.max(rows, 1), 24)));
  params.set('page', '1');
  params.set('output', 'json');

  const res = await fetchWithTimeout(
    `${ARCHIVE_BASE}/advancedsearch.php?${params.toString()}`,
    10000,
    signal
  );
  if (!res.ok) throw new Error(`Internet Archive HTTP ${res.status}`);
  const json = (await res.json()) as {
    response?: { docs?: Array<Record<string, unknown>> };
  };
  const docs: ArchiveDoc[] = (json.response?.docs || [])
    .map((d): ArchiveDoc | null => {
      const identifier = String(d.identifier || '').trim();
      if (!identifier) return null;
      const subjRaw = d.subject;
      const subjects = Array.isArray(subjRaw)
        ? subjRaw.map((x) => String(x || '').trim()).filter(Boolean).slice(0, 6)
        : typeof subjRaw === 'string' && subjRaw.trim()
          ? [subjRaw.trim()]
          : [];
      const licenseUrl = typeof d.licenseurl === 'string' ? d.licenseurl : undefined;
      const downloads = Number(d.downloads) || 0;
      return {
        identifier,
        title: readString(d.title) || identifier,
        creator: readString(d.creator) || 'Archival Recording',
        ...(licenseUrl ? { licenseUrl } : {}),
        subjects,
        downloads,
      };
    })
    .filter((d): d is ArchiveDoc => d !== null);

  const effectiveQuery =
    query.trim() ||
    (effectiveTag && effectiveTag !== 'All' && effectiveTag !== 'Archive' && effectiveTag !== '320k'
      ? effectiveTag
      : '');
  const out: Track[] = [];
  const batchSize = 6;
  for (let i = 0; i < docs.length; i += batchSize) {
    if (signal?.aborted) return [];
    const batch = await Promise.all(
      docs
        .slice(i, i + batchSize)
        .map((doc) => resolveDoc(doc, effectiveQuery, hasUserQuery, signal))
    );
    for (const tracks of batch) {
      for (const t of tracks) out.push(t);
    }
  }
  return rankTracksForSearch(out, effectiveQuery);
}
