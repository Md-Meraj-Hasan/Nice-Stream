import {
  AudioQuality,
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
  url: string;
  quality: AudioQuality;
  bitrateKbps: number;
  formatLabel: string;
  durationSeconds: number;
  isMp3: boolean;
}

async function fetchWithTimeout(url: string, timeoutMs = 10000): Promise<Response> {
  const controller = new AbortController();
  const timer = window.setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(url, {
      signal: controller.signal,
      headers: { Accept: 'application/json' },
    });
  } finally {
    window.clearTimeout(timer);
  }
}

function buildQuery(query: string, tag?: string): string {
  const cleanQ = normalizeSearchQuery(query).replace(/"/g, '');
  const cleanTag = (tag || '').trim().replace(/"/g, '');
  const skipTags = new Set(['all', 'archive', '320k']);
  const useTag = cleanTag && !skipTags.has(cleanTag.toLowerCase());

  // Require MP3 format availability on Archive for fast smooth playback.
  const parts = ['mediatype:(audio)', 'format:(MP3 OR "VBR MP3" OR "128Kbps MP3" OR "64Kbps MP3")'];
  if (cleanQ) {
    const words = cleanQ.split(/\s+/).filter((w) => w.length >= 2);
    if (words.length > 1) {
      parts.push(
        `(title:("${cleanQ}") OR creator:("${cleanQ}") OR (${words.join(' AND ')}))`
      );
    } else {
      parts.push(`(title:("${cleanQ}") OR creator:("${cleanQ}") OR subject:("${cleanQ}") OR "${cleanQ}")`);
    }
  }
  if (useTag) {
    parts.push(`(subject:("${cleanTag}") OR title:("${cleanTag}") OR "${cleanTag}")`);
  } else if (!cleanQ) {
    parts.push(
      '(ghazal OR sufi OR qawwali OR hindustani OR urdu OR hindi OR punjabi OR "mehdi hassan" OR "jagjit singh" OR "nusrat")'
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

async function resolveDoc(doc: ArchiveDoc): Promise<Track | null> {
  try {
    const res = await fetchWithTimeout(
      `${ARCHIVE_BASE}/metadata/${encodeURIComponent(doc.identifier)}`,
      9000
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

      // Strictly keep MP3 files for smooth, lightweight playback up to 320kbps.
      const isMp3 = lowerFmt.includes('mp3') || lowerName.endsWith('.mp3');
      if (!isMp3) continue;

      const bitrate = parseBitrate(file.bitrate, format, name);
      if (bitrate < 64) continue;
      const quality = resolveMp3Quality(bitrate);
      const encodedPath = name.split('/').map(encodeURIComponent).join('/');
      const url = `${ARCHIVE_BASE}/download/${encodeURIComponent(doc.identifier)}/${encodedPath}`;
      const formatLabel = `MP3 ${bitrate}k`;

      candidates.push({
        name,
        url,
        quality,
        bitrateKbps: bitrate,
        formatLabel,
        durationSeconds: parseDuration(file.length),
        isMp3: true,
      });
    }

    if (candidates.length === 0) return null;

    // Prefer highest smooth MP3 bitrate up to 320kbps, and prefer full-length tracks over tiny clips.
    candidates.sort((a, b) => {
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
    return {
      id: `archive:${doc.identifier}`,
      title: readString(meta.title) || doc.title || doc.identifier,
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
  } catch {
    return null;
  }
}

export async function searchArchiveTracks(
  query: string,
  tag?: string,
  rows = 16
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

  const res = await fetchWithTimeout(`${ARCHIVE_BASE}/advancedsearch.php?${params.toString()}`, 10000);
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

  const out: Track[] = [];
  const batchSize = 5;
  for (let i = 0; i < docs.length; i += batchSize) {
    const batch = await Promise.all(docs.slice(i, i + batchSize).map(resolveDoc));
    for (const t of batch) {
      if (t) out.push(t);
    }
  }
  return rankTracksForSearch(out, query || tag || '');
}
