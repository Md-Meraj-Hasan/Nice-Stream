import {
  AudioQuality,
  cleanTrackTitle,
  isRelevantMusicTrack,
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
    '-title:(quran OR interview OR podcast OR lecture OR sermon)',
  ];

  const effectiveLower = (cleanQ || cleanTag).toLowerCase();

  if (effectiveLower === 'pakistani ghazal' || effectiveLower === 'urdu ghazal') {
    parts.push(
      '(title:("mehdi hassan" OR "ghulam ali" OR "farida khanum" OR "iqbal bano" OR "abida parveen" OR "urdu ghazal" OR "pakistani ghazal") OR creator:("mehdi hassan" OR "ghulam ali" OR "farida khanum" OR "iqbal bano"))'
    );
    return parts.join(' AND ');
  }

  if (cleanQ) {
    const words = cleanQ.split(/\s+/).filter((w) => w.length >= 2);
    if (words.length > 1) {
      parts.push(
        `(title:("${cleanQ}") OR creator:("${cleanQ}") OR (title:(${words.join(' AND ')})))`
      );
    } else {
      parts.push(`(title:("${cleanQ}") OR creator:("${cleanQ}") OR subject:("${cleanQ}"))`);
    }
  }

  if (useTag && cleanTag.toLowerCase() !== 'pakistani ghazal') {
    if (cleanTag.toLowerCase() === 'ghazal') {
      parts.push(
        '(title:(ghazal OR "mehdi hassan" OR "ghulam ali" OR "jagjit singh" OR "farida khanum") OR subject:(ghazal))'
      );
    } else {
      parts.push(`(title:("${cleanTag}") OR subject:("${cleanTag}"))`);
    }
  } else if (!cleanQ) {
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
  return cleanTrackTitle(base.replace(/\.mp3$/i, '').replace(/-/g, ' '));
}

async function resolveDoc(
  doc: ArchiveDoc,
  effectiveQuery: string,
  signal?: AbortSignal
): Promise<Track | null> {
  try {
    if (signal?.aborted) return null;
    const res = await fetchWithTimeout(
      `${ARCHIVE_BASE}/metadata/${encodeURIComponent(doc.identifier)}`,
      8500,
      signal
    );
    if (!res.ok) return null;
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
      const fileTitle =
        typeof file.title === 'string' &&
        file.title.trim() &&
        !/vintagesense\.com/i.test(file.title)
          ? cleanTrackTitle(file.title)
          : cleanFileLabel(name);

      candidates.push({
        name,
        title: fileTitle,
        url,
        quality,
        bitrateKbps: bitrate,
        formatLabel,
        durationSeconds: parseDuration(file.length),
        isMp3: true,
      });
    }

    if (candidates.length === 0) return null;

    const qTokens = normalizeSearchQuery(effectiveQuery)
      .split(/\s+/)
      .filter((t) => t.length >= 3);

    // Prefer MP3 file matching user's search words, then smooth bitrate (>=96k up to 320k), then full-length duration.
    candidates.sort((a, b) => {
      const aMatch = qTokens.filter((t) => `${a.title} ${a.name}`.toLowerCase().includes(t)).length;
      const bMatch = qTokens.filter((t) => `${b.title} ${b.name}`.toLowerCase().includes(t)).length;
      if (bMatch !== aMatch) return bMatch - aMatch;

      const aShort = a.durationSeconds > 0 && a.durationSeconds < 30 ? 1 : 0;
      const bShort = b.durationSeconds > 0 && b.durationSeconds < 30 ? 1 : 0;
      if (aShort !== bShort) return aShort - bShort;

      const brDiff = b.bitrateKbps - a.bitrateKbps;
      if (brDiff !== 0) return brDiff;
      return a.name.toLowerCase().localeCompare(b.name.toLowerCase());
    });

    const best = candidates[0];
    const fallback =
      candidates.length > 1
        ? candidates.find((c) => c.url !== best.url && c.bitrateKbps <= best.bitrateKbps) || candidates[1]
        : undefined;

    const meta = json.metadata || {};
    const metaTitle = readString(meta.title) || doc.title || doc.identifier;
    const finalTitle = cleanTrackTitle(
      /vintagesense|songs\.pk|flvto|download_/i.test(metaTitle) && best.title.length > 4
        ? best.title
        : metaTitle
    );

    const track: Track = {
      id: `archive:${doc.identifier}`,
      title: finalTitle,
      artist: readString(meta.creator) || doc.creator || 'Archival Recording',
      source: 'archive',
      streamUrl: best.url,
      fallbackStreamUrl: fallback?.url,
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

    if (!isRelevantMusicTrack(track, effectiveQuery)) return null;
    return track;
  } catch {
    return null;
  }
}

export async function searchArchiveTracks(
  query: string,
  tag?: string,
  rows = 16,
  signal?: AbortSignal
): Promise<Track[]> {
  const q = buildQuery(query, tag);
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

  const effectiveQuery = query.trim() || (tag && tag !== 'All' && tag !== 'Archive' && tag !== '320k' ? tag : '');
  const out: Track[] = [];
  const batchSize = 6;
  for (let i = 0; i < docs.length; i += batchSize) {
    if (signal?.aborted) return [];
    const batch = await Promise.all(
      docs.slice(i, i + batchSize).map((doc) => resolveDoc(doc, effectiveQuery, signal))
    );
    for (const t of batch) {
      if (t) out.push(t);
    }
  }
  return rankTracksForSearch(out, effectiveQuery);
}
