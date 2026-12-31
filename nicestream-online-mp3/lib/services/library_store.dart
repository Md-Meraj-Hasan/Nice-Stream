import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import '../models/track.dart';

/// Local SQLite library store for Favorites, Playlists, History, and user-cached offline audio.
class LibraryStore {
  LibraryStore._();
  static final LibraryStore instance = LibraryStore._();

  Database? _db;

  Future<Database> _database() async {
    if (_db != null) return _db!;
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, 'nicestream_library.db');
    _db = await openDatabase(
      fullPath,
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE favorites (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            source TEXT NOT NULL,
            stream_url TEXT NOT NULL,
            fallback_stream_url TEXT,
            artwork_url TEXT,
            duration_seconds INTEGER NOT NULL DEFAULT 0,
            quality TEXT NOT NULL,
            bitrate_kbps INTEGER NOT NULL DEFAULT 0,
            format_label TEXT NOT NULL,
            tags_json TEXT,
            license TEXT,
            local_file_path TEXT,
            added_at_ms INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE history (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            source TEXT NOT NULL,
            stream_url TEXT NOT NULL,
            fallback_stream_url TEXT,
            artwork_url TEXT,
            duration_seconds INTEGER NOT NULL DEFAULT 0,
            quality TEXT NOT NULL,
            bitrate_kbps INTEGER NOT NULL DEFAULT 0,
            format_label TEXT NOT NULL,
            tags_json TEXT,
            license TEXT,
            local_file_path TEXT,
            added_at_ms INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE downloads (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            source TEXT NOT NULL,
            stream_url TEXT NOT NULL,
            fallback_stream_url TEXT,
            artwork_url TEXT,
            duration_seconds INTEGER NOT NULL DEFAULT 0,
            quality TEXT NOT NULL,
            bitrate_kbps INTEGER NOT NULL DEFAULT 0,
            format_label TEXT NOT NULL,
            tags_json TEXT,
            license TEXT,
            local_file_path TEXT NOT NULL,
            added_at_ms INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE playlists (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            created_at_ms INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE playlist_tracks (
            playlist_id INTEGER NOT NULL,
            track_id TEXT NOT NULL,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            source TEXT NOT NULL,
            stream_url TEXT NOT NULL,
            fallback_stream_url TEXT,
            artwork_url TEXT,
            duration_seconds INTEGER NOT NULL DEFAULT 0,
            quality TEXT NOT NULL,
            bitrate_kbps INTEGER NOT NULL DEFAULT 0,
            format_label TEXT NOT NULL,
            tags_json TEXT,
            license TEXT,
            local_file_path TEXT,
            added_at_ms INTEGER NOT NULL,
            PRIMARY KEY (playlist_id, track_id)
          )
        ''');
      },
    );
    return _db!;
  }

  Future<List<Track>> getFavorites() async {
    final db = await _database();
    final rows = await db.query('favorites', orderBy: 'added_at_ms DESC');
    return rows.map(Track.fromMap).toList();
  }

  Future<bool> toggleFavorite(Track track) async {
    final db = await _database();
    final existing = await db.query(
      'favorites',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [track.id],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      await db.delete('favorites', where: 'id = ?', whereArgs: [track.id]);
      return false;
    }
    await db.insert(
      'favorites',
      track.copyWith(addedAtMs: DateTime.now().millisecondsSinceEpoch).toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return true;
  }

  Future<void> recordHistory(Track track) async {
    final db = await _database();
    await db.insert(
      'history',
      track.copyWith(addedAtMs: DateTime.now().millisecondsSinceEpoch).toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await db.rawDelete(
      'DELETE FROM history WHERE id NOT IN (SELECT id FROM history ORDER BY added_at_ms DESC LIMIT 60)',
    );
  }

  Future<List<Track>> getHistory({int limit = 40}) async {
    final db = await _database();
    final rows = await db.query('history', orderBy: 'added_at_ms DESC', limit: limit);
    return rows.map(Track.fromMap).toList();
  }

  Future<void> clearHistory() async {
    final db = await _database();
    await db.delete('history');
  }

  Future<List<Playlist>> getPlaylists() async {
    final db = await _database();
    final rows = await db.rawQuery('''
      SELECT p.id, p.name, p.created_at_ms, COUNT(pt.track_id) AS track_count
      FROM playlists p
      LEFT JOIN playlist_tracks pt ON pt.playlist_id = p.id
      GROUP BY p.id
      ORDER BY p.created_at_ms DESC
    ''');
    return rows
        .map(
          (r) => Playlist(
            id: (r['id'] as num).toInt(),
            name: (r['name'] ?? '').toString(),
            createdAtMs: (r['created_at_ms'] as num?)?.toInt() ?? 0,
            trackCount: (r['track_count'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();
  }

  Future<int> createPlaylist(String name) async {
    final db = await _database();
    return db.insert('playlists', {
      'name': name.trim(),
      'created_at_ms': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> addTrackToPlaylist(int playlistId, Track track) async {
    final db = await _database();
    final map = track.copyWith(addedAtMs: DateTime.now().millisecondsSinceEpoch).toMap();
    map['playlist_id'] = playlistId;
    map['track_id'] = map.remove('id');
    await db.insert(
      'playlist_tracks',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Track>> getPlaylistTracks(int playlistId) async {
    final db = await _database();
    final rows = await db.query(
      'playlist_tracks',
      where: 'playlist_id = ?',
      whereArgs: [playlistId],
      orderBy: 'added_at_ms DESC',
    );
    return rows.map((row) {
      final copy = Map<String, Object?>.from(row);
      copy['id'] = copy.remove('track_id');
      return Track.fromMap(copy);
    }).toList();
  }

  Future<void> deletePlaylist(int playlistId) async {
    final db = await _database();
    await db.delete('playlist_tracks', where: 'playlist_id = ?', whereArgs: [playlistId]);
    await db.delete('playlists', where: 'id = ?', whereArgs: [playlistId]);
  }

  Future<List<Track>> getDownloads() async {
    final db = await _database();
    final rows = await db.query('downloads', orderBy: 'added_at_ms DESC');
    final valid = <Track>[];
    for (final row in rows) {
      final t = Track.fromMap(row);
      if (t.localFilePath != null && await File(t.localFilePath!).exists()) {
        valid.add(t);
      } else {
        await db.delete('downloads', where: 'id = ?', whereArgs: [t.id]);
      }
    }
    return valid;
  }

  Future<Track> downloadAndCacheTrack(
    Track track, {
    void Function(double progress)? onProgress,
  }) async {
    final docsDir = await getApplicationDocumentsDirectory();
    final cacheDir = Directory(p.join(docsDir.path, 'nicestream_cache'));
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }

    final safeId = track.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final ext = track.quality == AudioQuality.flac ? 'flac' : 'mp3';
    final targetPath = p.join(cacheDir.path, '$safeId.$ext');
    final tempFile = File('$targetPath.part');
    final finalFile = File(targetPath);

    final urls = <String>[
      track.streamUrl,
      if (track.fallbackStreamUrl != null && track.fallbackStreamUrl != track.streamUrl)
        track.fallbackStreamUrl!,
    ];

    Exception? lastError;
    final client = http.Client();
    try {
      for (final url in urls) {
        IOSink? sink;
        try {
          final request = http.Request('GET', Uri.parse(url))
            ..headers.addAll(const {
              'User-Agent': 'NiceStream/1.0 (+https://github.com/Md-Meraj-Hasan/Online-MP3)',
              'Accept': '*/*',
            });
          final streamed = await client.send(request).timeout(const Duration(seconds: 25));
          if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
            throw HttpException('HTTP ${streamed.statusCode} while caching audio.');
          }
          final total = streamed.contentLength ?? 0;
          var received = 0;
          sink = tempFile.openWrite();
          await for (final chunk in streamed.stream) {
            sink.add(chunk);
            received += chunk.length;
            if (total > 0 && onProgress != null) {
              onProgress((received / total).clamp(0.0, 1.0));
            }
          }
          await sink.flush();
          await sink.close();
          sink = null;

          if (await tempFile.length() == 0) {
            throw const FileSystemException('Downloaded audio file was empty.');
          }
          if (await finalFile.exists()) {
            await finalFile.delete();
          }
          await tempFile.rename(finalFile.path);

          final cachedTrack = track.copyWith(
            localFilePath: finalFile.path,
            addedAtMs: DateTime.now().millisecondsSinceEpoch,
          );
          final db = await _database();
          await db.insert(
            'downloads',
            cachedTrack.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          return cachedTrack;
        } catch (err) {
          await sink?.close();
          if (await tempFile.exists()) {
            await tempFile.delete();
          }
          lastError = err is Exception ? err : Exception(err.toString());
        }
      }
    } finally {
      client.close();
    }

    throw lastError ?? const HttpException('Could not cache audio file.');
  }

  Future<void> removeDownload(String trackId) async {
    final db = await _database();
    final rows = await db.query('downloads', where: 'id = ?', whereArgs: [trackId], limit: 1);
    if (rows.isNotEmpty) {
      final path = rows.first['local_file_path'] as String?;
      if (path != null && path.isNotEmpty) {
        final f = File(path);
        if (await f.exists()) {
          await f.delete();
        }
      }
      await db.delete('downloads', where: 'id = ?', whereArgs: [trackId]);
    }
  }
}
