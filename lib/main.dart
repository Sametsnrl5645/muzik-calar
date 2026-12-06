 import 'dart:io';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

void main() => runApp(const LunaApp());

// ============================================================
// MODELLER
// ============================================================
enum RepeatMode { none, one, all }

class Song {
  final int? id;
  final String path;
  final String name;
  final String? artist;
  final String? album;
  final String? genre;
  final String? albumArtPath;
  final int? duration;
  final int playCount;
  final String? lastPlayed;
  final bool isFavorite;
  final String addedAt;

  Song({
    this.id,
    required this.path,
    required this.name,
    this.artist,
    this.album,
    this.genre,
    this.albumArtPath,
    this.duration,
    this.playCount = 0,
    this.lastPlayed,
    this.isFavorite = false,
    required this.addedAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'path': path,
        'name': name,
        'artist': artist,
        'album': album,
        'genre': genre,
        'albumArtPath': albumArtPath,
        'duration': duration,
        'playCount': playCount,
        'lastPlayed': lastPlayed,
        'isFavorite': isFavorite ? 1 : 0,
        'addedAt': addedAt,
      };

  factory Song.fromMap(Map<String, dynamic> m) => Song(
        id: m['id'],
        path: m['path'],
        name: m['name'],
        artist: m['artist'],
        album: m['album'],
        genre: m['genre'],
        albumArtPath: m['albumArtPath'],
        duration: m['duration'],
        playCount: m['playCount'] ?? 0,
        lastPlayed: m['lastPlayed'],
        isFavorite: m['isFavorite'] == 1,
        addedAt: m['addedAt'] ?? DateTime.now().toIso8601String(),
      );

  Song copyWith({
    int? playCount,
    String? lastPlayed,
    bool? isFavorite,
  }) {
    return Song(
      id: id,
      path: path,
      name: name,
      artist: artist,
      album: album,
      genre: genre,
      albumArtPath: albumArtPath,
      duration: duration,
      playCount: playCount ?? this.playCount,
      lastPlayed: lastPlayed ?? this.lastPlayed,
      isFavorite: isFavorite ?? this.isFavorite,
      addedAt: addedAt,
    );
  }
}

class Playlist {
  final int? id;
  final String name;
  final String createdAt;
  Playlist({this.id, required this.name, required this.createdAt});
  Map<String, dynamic> toMap() => {'id': id, 'name': name, 'createdAt': createdAt};
  factory Playlist.fromMap(Map<String, dynamic> m) => Playlist(
        id: m['id'],
        name: m['name'],
        createdAt: m['createdAt'] ?? DateTime.now().toIso8601String(),
      );
}

// ============================================================
// VERİTABANI
// ============================================================
class DatabaseHelper {
  static Database? _db;
  Future<Database> get db async => _db ??= await _init();

  Future<Database> _init() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = join(dir.path, 'luna.db');
    return await openDatabase(path, version: 2, onCreate: (db, version) async {
      await db.execute('''
        CREATE TABLE songs(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          path TEXT NOT NULL,
          name TEXT NOT NULL,
          artist TEXT,
          album TEXT,
          genre TEXT,
          albumArtPath TEXT,
          duration INTEGER,
          playCount INTEGER DEFAULT 0,
          lastPlayed TEXT,
          isFavorite INTEGER DEFAULT 0,
          addedAt TEXT
        )
      ''');
      await db.execute('''
        CREATE TABLE playlists(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          createdAt TEXT
        )
      ''');
      await db.execute('''
        CREATE TABLE playlist_songs(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          playlistId INTEGER NOT NULL,
          songId INTEGER NOT NULL,
          position INTEGER NOT NULL,
          FOREIGN KEY(playlistId) REFERENCES playlists(id),
          FOREIGN KEY(songId) REFERENCES songs(id)
        )
      ''');
      await db.execute('''
        CREATE TABLE settings(
          key TEXT PRIMARY KEY,
          value TEXT
        )
      ''');
    }, onUpgrade: (db, oldVersion, newVersion) async {
      if (oldVersion < 2) {
        await db.execute('ALTER TABLE songs ADD COLUMN genre TEXT');
        await db.execute('ALTER TABLE songs ADD COLUMN albumArtPath TEXT');
      }
    });
  }

  Future<String?> getSetting(String key) async {
    final d = await db;
    final res = await d.query('settings', where: 'key = ?', whereArgs: [key]);
    return res.isNotEmpty ? res.first['value'] as String? : null;
  }

  Future<void> setSetting(String key, String value) async {
    final d = await db;
    await d.insert('settings', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> insertSong(Song s) async {
    final d = await db;
    return await d.insert('songs', s.toMap());
  }

  Future<List<Song>> getSongs() async {
    final d = await db;
    final list = await d.query('songs', orderBy: 'addedAt DESC');
    return list.map((m) => Song.fromMap(m)).toList();
  }

  Future<Song?> getSongById(int id) async {
    final d = await db;
    final res = await d.query('songs', where: 'id = ?', whereArgs: [id]);
    return res.isNotEmpty ? Song.fromMap(res.first) : null;
  }

  Future<int> updateSong(Song s) async {
    final d = await db;
    return await d.update('songs', s.toMap(), where: 'id = ?', whereArgs: [s.id]);
  }

  Future<int> deleteSong(int id) async {
    final d = await db;
    await d.delete('playlist_songs', where: 'songId = ?', whereArgs: [id]);
    return await d.delete('songs', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> toggleFavorite(int id, bool val) async {
    final d = await db;
    return await d.update('songs', {'isFavorite': val ? 1 : 0}, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Song>> getFavorites() async {
    final d = await db;
    final list = await d.query('songs', where: 'isFavorite = ?', whereArgs: [1], orderBy: 'addedAt DESC');
    return list.map((m) => Song.fromMap(m)).toList();
  }

  Future<List<Song>> getRecentlyPlayed() async {
    final d = await db;
    final list = await d.query('songs',
        where: 'lastPlayed IS NOT NULL',
        orderBy: 'lastPlayed DESC',
        limit: 50);
    return list.map((m) => Song.fromMap(m)).toList();
  }

  Future<int> incrementPlayCount(int id, String lastPlayed) async {
    final d = await db;
    final song = await getSongById(id);
    if (song == null) return 0;
    return await updateSong(song.copyWith(playCount: song.playCount + 1, lastPlayed: lastPlayed));
  }

  Future<int> insertPlaylist(Playlist p) async {
    final d = await db;
    return await d.insert('playlists', p.toMap());
  }

  Future<List<Playlist>> getPlaylists() async {
    final d = await db;
    final list = await d.query('playlists', orderBy: 'createdAt DESC');
    return list.map((m) => Playlist.fromMap(m)).toList();
  }

  Future<int> deletePlaylist(int id) async {
    final d = await db;
    await d.delete('playlist_songs', where: 'playlistId = ?', whereArgs: [id]);
    return await d.delete('playlists', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> addSongToPlaylist(int playlistId, int songId, int position) async {
    final d = await db;
    return await d.insert('playlist_songs', {
      'playlistId': playlistId,
      'songId': songId,
      'position': position,
    });
  }

  Future<List<Song>> getPlaylistSongs(int playlistId) async {
    final d = await db;
    final list = await d.rawQuery('''
      SELECT s.* FROM songs s
      JOIN playlist_songs ps ON s.id = ps.songId
      WHERE ps.playlistId = ?
      ORDER BY ps.position
    ''', [playlistId]);
    return list.map((m) => Song.fromMap(m)).toList();
  }

  Future<int> removeSongFromPlaylist(int playlistId, int songId) async {
    final d = await db;
    return await d.delete('playlist_songs',
        where: 'playlistId = ? AND songId = ?', whereArgs: [playlistId, songId]);
  }
}

// ============================================================
// UYGULAMA DURUMU + HEY LUNA AKILLI ŞARKI EŞLEŞTİRME
// ============================================================
class LunaState extends ChangeNotifier {
  final DatabaseHelper _db = DatabaseHelper();
  final AudioPlayer _player = AudioPlayer();

  List<Song> _library = [];
  List<Song> _queue = [];
  int? _currentIndex;
  bool _isPlaying = false;
  RepeatMode _repeatMode = RepeatMode.all;
  bool _isShuffle = false;
  double _volume = 0.8;
  double _speed = 1.0;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Timer? _sleepTimer;
  int _sleepSecondsLeft = 0;
  ThemeMode _themeMode = ThemeMode.dark;
  bool _autoPlayOnLaunch = true;
  bool _hasAutoStarted = false;
  bool _isSeeking = false;

  bool _heyLunaActive = false;
  String _lunaHypeMessage = 'Hey Luna! Hangi şarkıyı açayım sahip?';

  List<Song> get library => _library;
  List<Song> get queue => _queue;
  int? get currentIndex => _currentIndex;
  Song? get currentSong =>
      _currentIndex != null && _currentIndex! >= 0 && _currentIndex! < _queue.length
          ? _queue[_currentIndex!]
          : null;
  bool get isPlaying => _isPlaying;
  RepeatMode get repeatMode => _repeatMode;
  bool get isShuffle => _isShuffle;
  double get volume => _volume;
  double get speed => _speed;
  Duration get position => _position;
  Duration get duration => _duration;
  int get sleepSecondsLeft => _sleepSecondsLeft;
  ThemeMode get themeMode => _themeMode;
  bool get autoPlayOnLaunch => _autoPlayOnLaunch;
  bool get heyLunaActive => _heyLunaActive;
  String get lunaHypeMessage => _lunaHypeMessage;

  LunaState() {
    _bootstrap();
  }

  void triggerHeyLuna() {
    _heyLunaActive = true;
    _lunaHypeMessage = 'Buradayım sahip! Çubuğa dokun, şarkı ismini söyle, hemen açayım!';
    notifyListeners();
  }

  void dismissHeyLuna() {
    _heyLunaActive = false;
    notifyListeners();
  }

  String _normalizeText(String input) {
    final lower = input.toLowerCase();
    return lower
        .replaceAll('ç', 'c')
        .replaceAll('ğ', 'g')
        .replaceAll('ı', 'i')
        .replaceAll('İ', 'i')
        .replaceAll('ö', 'o')
        .replaceAll('ş', 's')
        .replaceAll('ü', 'u')
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Kütüphanedeki şarkıların görünen adı ve dosya adına göre en iyi eşleşeni bulur.
  Future<Song?> playSongBy SpokenOrTypedName(String rawQuery) async {
    final cleanedQuery = _normalizeText(
      rawQuery
          .replaceAll(RegExp(r'\b(hey luna|luna|ac|cal|sarkisini ac|sarkiyi ac|muzigini ac)\b', caseSensitive: false), ' '),
    );
    if (cleanedQuery.isEmpty) {
      _lunaHypeMessage = 'Şarkının adını tam duyamadım sahip, bir daha söyler misin?';
      notifyListeners();
      return null;
    }

    if (_library.isEmpty) {
      _library = await _db.getSongs();
    }
    if (_library.isEmpty) {
      _lunaHypeMessage = 'Kütüphanede hiç şarkı yok sahip, önce + ile şarkı ekleyelim!';
      notifyListeners();
      return null;
    }

    final queryTokens = cleanedQuery.split(' ').where((t) => t.length >= 2).toList();

    Song? bestSong;
    int bestScore = 0;

    for (final song in _library) {
      final baseFileName = basenameWithoutExtension(song.path);
      final normSongName = _normalizeText(song.name);
      final normFileName = _normalizeText(baseFileName);
      final normArtist = _normalizeText(song.artist ?? '');

      int score = 0;

      if (normSongName == cleanedQuery || normFileName == cleanedQuery) {
        score += 120;
      }
      if (normSongName.contains(cleanedQuery) || cleanedQuery.contains(normSongName)) {
        score += 80;
      }
      if (normFileName.contains(cleanedQuery) || cleanedQuery.contains(normFileName)) {
        score += 85;
      }

      for (final token in queryTokens) {
        if (normSongName.contains(token)) score += 22;
        if (normFileName.contains(token)) score += 26;
        if (normArtist.contains(token)) score += 10;
      }

      if (score > bestScore) {
        bestScore = score;
        bestSong = song;
      }
    }

    if (bestSong != null && bestScore >= 20) {
      final targetIndex = _library.indexWhere((s) => s.path == bestSong!.path && s.name == bestSong.name);
      await playQueue(_library, index: targetIndex >= 0 ? targetIndex : 0);
      _lunaHypeMessage = 'Harika seçim sahip! "${bestSong.name}" dosyasını buldum ve hevesle çalıyorum!';
      notifyListeners();
      return bestSong;
    }

    _lunaHypeMessage = '"$rawQuery" adına uyan bir müzik dosyası bulamadım sahip, başka bir isim dener misin?';
    notifyListeners();
    return null;
  }

  Future<void> _bootstrap() async {
    await _loadSettings();
    await _initPlayer();
    await _loadLibrary();
  }

  Future<void> _initPlayer() async {
    try {
      await _player.setPlayerMode(PlayerMode.mediaPlayer);
      await _player.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: false,
            stayAwake: true,
            contentType: AndroidContentType.music,
            usageType: AndroidUsageType.media,
            audioFocus: AndroidAudioFocus.gain,
          ),
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playback,
            options: const {
              AVAudioSessionOptions.allowBluetooth,
              AVAudioSessionOptions.allowBluetoothA2DP,
            },
          ),
        ),
      );
    } catch (_) {}

    _player.onPlayerStateChanged.listen((state) {
      if (state == PlayerState.playing) {
        _isPlaying = true;
      } else if (state == PlayerState.paused) {
        _isPlaying = false;
      } else if (state == PlayerState.stopped || state == PlayerState.completed) {
        _isPlaying = false;
        if (state == PlayerState.stopped && !_isSeeking) {
          _position = Duration.zero;
        }
      }
      notifyListeners();
    });

    _player.onPositionChanged.listen((p) {
      if (!_isSeeking) {
        _position = p;
        notifyListeners();
      }
    });

    _player.onDurationChanged.listen((d) {
      _duration = d;
      notifyListeners();
    });

    _player.onPlayerComplete.listen((_) {
      _position = Duration.zero;
      if (_repeatMode == RepeatMode.one) {
        _player.seek(Duration.zero);
        _player.resume();
        _isPlaying = true;
        notifyListeners();
      } else {
        next();
      }
    });

    await _player.setReleaseMode(ReleaseMode.stop);
    await _player.setVolume(_volume);
    await _player.setPlaybackRate(_speed);
  }

  Future<void> _loadLibrary() async {
    _library = await _db.getSongs();
    if (_queue.isEmpty && _library.isNotEmpty) {
      _queue = List.of(_library);
      _currentIndex = 0;
    }
    notifyListeners();

    if (_autoPlayOnLaunch && !_hasAutoStarted && _queue.isNotEmpty) {
      _hasAutoStarted = true;
      await playQueue(_queue, index: _currentIndex ?? 0);
    }
  }

  Future<void> _loadSettings() async {
    final theme = await _db.getSetting('theme');
    if (theme == 'light') {
      _themeMode = ThemeMode.light;
    } else if (theme == 'dark') {
      _themeMode = ThemeMode.dark;
    }

    final vol = await _db.getSetting('volume');
    if (vol != null) _volume = (double.tryParse(vol) ?? 0.8).clamp(0.0, 1.0);

    final autoPlay = await _db.getSetting('auto_play_on_launch');
    if (autoPlay != null) _autoPlayOnLaunch = autoPlay == 'true';

    notifyListeners();
  }

  Future<void> playQueue(List<Song> queue, {int index = 0}) async {
    if (queue.isEmpty) return;
    _queue = List.of(queue);
    _currentIndex = index.clamp(0, _queue.length - 1);
    await _playCurrent();
  }

  Future<void> _playCurrent() async {
    if (_currentIndex == null || _currentIndex! < 0 || _currentIndex! >= _queue.length) return;
    final song = _queue[_currentIndex!];
    final file = File(song.path);
    if (!file.existsSync()) {
      _isPlaying = false;
      notifyListeners();
      return;
    }

    _position = Duration.zero;
    _duration = Duration.zero;
    await _player.stop();
    await _player.setSource(DeviceFileSource(song.path));
    await _player.setVolume(_volume);
    await _player.setPlaybackRate(_speed);
    await _player.resume();
    _isPlaying = true;

    if (song.id != null) {
      await _db.incrementPlayCount(song.id!, DateTime.now().toIso8601String());
    }
    notifyListeners();
  }

  Future<void> pause() async {
    if (currentSong == null) return;
    await _player.pause();
    _isPlaying = false;
    notifyListeners();
  }

  Future<void> resume() async {
    if (currentSong == null) return;
    if (_player.source == null) {
      await _playCurrent();
      return;
    }
    await _player.setVolume(_volume);
    await _player.setPlaybackRate(_speed);
    await _player.resume();
    _isPlaying = true;
    notifyListeners();
  }

  Future<void> stopPlayback() async {
    await _player.stop();
    _position = Duration.zero;
    _isPlaying = false;
    notifyListeners();
  }

  Future<void> togglePlayPause() async {
    if (currentSong == null) {
      if (_library.isNotEmpty) {
        await playQueue(_library, index: 0);
      }
      return;
    }

    if (_isPlaying) {
      await pause();
    } else {
      await resume();
    }
  }

  void beginSeek() {
    _isSeeking = true;
  }

  void previewSeek(Duration pos) {
    _position = pos;
    notifyListeners();
  }

  Future<void> seek(Duration pos) async {
    _position = pos;
    await _player.seek(pos);
    _isSeeking = false;
    notifyListeners();
  }

  Future<void> next() async {
    if (_queue.isEmpty) return;
    int nextIdx;
    if (_isShuffle) {
      nextIdx = math.Random().nextInt(_queue.length);
      if (_queue.length > 1 && nextIdx == _currentIndex) {
        nextIdx = (nextIdx + 1) % _queue.length;
      }
    } else {
      nextIdx = (_currentIndex ?? -1) + 1;
      if (nextIdx >= _queue.length) {
        if (_repeatMode == RepeatMode.all) {
          nextIdx = 0;
        } else {
          await stopPlayback();
          return;
        }
      }
    }
    _currentIndex = nextIdx;
    await _playCurrent();
  }

  Future<void> previous() async {
    if (_queue.isEmpty) return;
    if (_position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }
    int prev = (_currentIndex ?? 0) - 1;
    if (prev < 0) {
      if (_repeatMode == RepeatMode.all) {
        prev = _queue.length - 1;
      } else {
        await seek(Duration.zero);
        return;
      }
    }
    _currentIndex = prev;
    await _playCurrent();
  }

  void cycleRepeat() {
    _repeatMode = RepeatMode.values[(_repeatMode.index + 1) % RepeatMode.values.length];
    notifyListeners();
  }

  void toggleShuffle() {
    _isShuffle = !_isShuffle;
    notifyListeners();
  }

  void setVolume(double v) {
    _volume = v.clamp(0.0, 1.0);
    _player.setVolume(_volume);
    _db.setSetting('volume', _volume.toString());
    notifyListeners();
  }

  void setSpeed(double v) {
    _speed = v.clamp(0.5, 2.0);
    _player.setPlaybackRate(_speed);
    notifyListeners();
  }

  void setAutoPlayOnLaunch(bool value) {
    _autoPlayOnLaunch = value;
    _db.setSetting('auto_play_on_launch', value.toString());
    notifyListeners();
  }

  void addToQueue(Song song, {int? index}) {
    if (index == null) {
      _queue.add(song);
    } else {
      _queue.insert(index.clamp(0, _queue.length), song);
    }
    _currentIndex ??= 0;
    notifyListeners();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length) return;
    _queue.removeAt(index);
    if (_currentIndex == index) {
      stopPlayback();
      _currentIndex = _queue.isEmpty ? null : 0;
    } else if (_currentIndex != null && _currentIndex! > index) {
      _currentIndex = _currentIndex! - 1;
    }
    notifyListeners();
  }

  void clearQueue() {
    _queue.clear();
    _currentIndex = null;
    stopPlayback();
  }

  void startSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    _sleepSecondsLeft = minutes * 60;
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_sleepSecondsLeft > 0) {
        _sleepSecondsLeft--;
        notifyListeners();
      } else {
        _sleepTimer?.cancel();
        pause();
      }
    });
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepSecondsLeft = 0;
    notifyListeners();
  }

  void setTheme(ThemeMode mode) {
    _themeMode = mode;
    _db.setSetting('theme', mode == ThemeMode.light ? 'light' : 'dark');
    notifyListeners();
  }

  Future<void> addSongToLibrary(Song song, {bool autoPlayNew = true}) async {
    final id = await _db.insertSong(song);
    final map = song.toMap();
    map['id'] = id;
    final created = Song.fromMap(map);
    _library.insert(0, created);
    _queue.insert(0, created);
    notifyListeners();

    if (autoPlayNew) {
      await playQueue(_queue, index: 0);
    }
  }

  Future<void> deleteLibrarySong(int id) async {
    await _db.deleteSong(id);
    _library.removeWhere((s) => s.id == id);
    _queue.removeWhere((s) => s.id == id);
    if (_currentIndex != null && _currentIndex! >= _queue.length) {
      _currentIndex = _queue.isEmpty ? null : 0;
      if (_currentIndex == null) await stopPlayback();
    }
    notifyListeners();
  }

  Future<void> toggleFavoriteSong(int id, bool val) async {
    await _db.toggleFavorite(id, val);
    final idx = _library.indexWhere((s) => s.id == id);
    if (idx != -1) {
      _library[idx] = _library[idx].copyWith(isFavorite: val);
    }
    final qIdx = _queue.indexWhere((s) => s.id == id);
    if (qIdx != -1) {
      _queue[qIdx] = _queue[qIdx].copyWith(isFavorite: val);
    }
    notifyListeners();
  }

  Future<List<Song>> getFavorites() => _db.getFavorites();
  Future<List<Song>> getRecentlyPlayed() => _db.getRecentlyPlayed();

  Future<List<Playlist>> getPlaylists() => _db.getPlaylists();
  Future<int> createPlaylist(String name) async {
    final id = await _db.insertPlaylist(
        Playlist(name: name, createdAt: DateTime.now().toIso8601String()));
    notifyListeners();
    return id;
  }

  Future<void> deletePlaylist(int id) async {
    await _db.deletePlaylist(id);
    notifyListeners();
  }

  Future<List<Song>> getPlaylistSongs(int id) => _db.getPlaylistSongs(id);

  Future<void> addSongToPlaylist(int playlistId, int songId) async {
    final songs = await _db.getPlaylistSongs(playlistId);
    await _db.addSongToPlaylist(playlistId, songId, songs.length);
    notifyListeners();
  }

  @override
  void dispose() {
    _sleepTimer?.cancel();
    _player.dispose();
    super.dispose();
  }
}

// ============================================================
// LARK PLAYER GÖRSEL & ANİMASYON BİLEŞENLERİ
// ============================================================
const Color kLarkCyan = Color(0xFF00E5FF);
const Color kLarkViolet = Color(0xFF7C4DFF);
const Color kLarkPink = Color(0xFFFF4081);
const Color kLarkDarkBg = Color(0xFF090D16);
const Color kLarkDarkCard = Color(0xFF131A2A);
const Color kLarkDarkElevated = Color(0xFF1C263B);

String formatDuration(Duration d) {
  final safeSeconds = d.inSeconds < 0 ? 0 : d.inSeconds;
  final m = (safeSeconds ~/ 60).remainder(60).toString().padLeft(2, '0');
  final s = safeSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
}

Widget lunaAlbumArt(
  Song? song, {
  double size = 50,
  double radius = 14,
  bool animate = false,
}) {
  final hasArt = song != null &&
      song.albumArtPath != null &&
      File(song.albumArtPath!).existsSync();

  return AnimatedContainer(
    duration: const Duration(milliseconds: 240),
    width: size,
    height: size,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: hasArt
          ? null
          : const LinearGradient(
              colors: [Color(0xFF162238), Color(0xFF231942)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
      border: Border.all(
        color: animate ? kLarkCyan.withOpacity(0.75) : Colors.white.withOpacity(0.08),
        width: animate ? 1.5 : 1,
      ),
      boxShadow: animate
          ? [
              BoxShadow(
                color: kLarkCyan.withOpacity(0.28),
                blurRadius: 14,
                spreadRadius: 1,
              ),
            ]
          : null,
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: hasArt
          ? Image.file(File(song!.albumArtPath!), fit: BoxFit.cover)
          : Image.asset('assets/images/luna_music_logo.jpg', fit: BoxFit.cover),
    ),
  );
}

class LarkAmbientGlow extends StatefulWidget {
  final bool isPlaying;
  const LarkAmbientGlow({super.key, required this.isPlaying});

  @override
  State<LarkAmbientGlow> createState() => _LarkAmbientGlowState();
}

class _LarkAmbientGlowState extends State<LarkAmbientGlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 10));
    if (widget.isPlaying) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant LarkAmbientGlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!widget.isPlaying && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final angle = _ctrl.value * 2 * math.pi;
        return IgnorePointer(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                top: -60 + math.sin(angle) * 24,
                left: -50 + math.cos(angle) * 28,
                child: Container(
                  width: 260,
                  height: 260,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        kLarkCyan.withOpacity(widget.isPlaying ? 0.22 : 0.10),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: -80 + math.cos(angle * 0.8) * 26,
                right: -60 + math.sin(angle * 0.8) * 24,
                child: Container(
                  width: 300,
                  height: 300,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        kLarkViolet.withOpacity(widget.isPlaying ? 0.24 : 0.11),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class LarkWaveBars extends StatefulWidget {
  final bool isPlaying;
  final int count;
  final double height;
  final Color color;

  const LarkWaveBars({
    super.key,
    required this.isPlaying,
    this.count = 16,
    this.height = 20,
    this.color = kLarkCyan,
  });

  @override
  State<LarkWaveBars> createState() => _LarkWaveBarsState();
}

class _LarkWaveBarsState extends State<LarkWaveBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.isPlaying) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant LarkWaveBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!widget.isPlaying && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = _ctrl.value * 2 * math.pi;
        return SizedBox(
          height: widget.height,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(widget.count, (i) {
              final factor = widget.isPlaying
                  ? (0.22 + 0.78 * ((math.sin(t * 2 + i * 0.72) + 1) * 0.5))
                  : 0.24;
              return Container(
                width: 3.5,
                height: (widget.height * factor).clamp(4.0, widget.height),
                margin: const EdgeInsets.symmetric(horizontal: 1.8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      widget.color,
                      kLarkViolet.withOpacity(0.9),
                    ],
                  ),
                ),
              );
            }),
          ),
        );
      },
    );
  }
}

class LarkStageArtwork extends StatefulWidget {
  final Song? song;
  final bool isPlaying;

  const LarkStageArtwork({
    super.key,
    required this.song,
    required this.isPlaying,
  });

  @override
  State<LarkStageArtwork> createState() => _LarkStageArtworkState();
}

class _LarkStageArtworkState extends State<LarkStageArtwork>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinCtrl;

  @override
  void initState() {
    super.initState();
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    );
    if (widget.isPlaying) _spinCtrl.repeat();
  }

  @override
  void didUpdateWidget(covariant LarkStageArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_spinCtrl.isAnimating) {
      _spinCtrl.repeat();
    } else if (!widget.isPlaying && _spinCtrl.isAnimating) {
      _spinCtrl.stop();
    }
  }

  @override
  void dispose() {
    _spinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasArt = widget.song != null &&
        widget.song!.albumArtPath != null &&
        File(widget.song!.albumArtPath!).existsSync();

    return Center(
      child: AnimatedScale(
        scale: widget.isPlaying ? 1.0 : 0.95,
        duration: const Duration(milliseconds: 300),
        child: Container(
          width: 248,
          height: 248,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(36),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                kLarkCyan.withOpacity(widget.isPlaying ? 0.85 : 0.35),
                kLarkViolet.withOpacity(widget.isPlaying ? 0.85 : 0.35),
                kLarkPink.withOpacity(widget.isPlaying ? 0.65 : 0.25),
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: kLarkCyan.withOpacity(widget.isPlaying ? 0.28 : 0.10),
                blurRadius: 32,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Container(
            decoration: BoxDecoration(
              color: kLarkDarkCard,
              borderRadius: BorderRadius.circular(31),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(31),
              child: hasArt
                  ? Image.file(File(widget.song!.albumArtPath!), fit: BoxFit.cover)
                  : Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: Image.asset(
                            'assets/images/luna_music_logo.jpg',
                            fit: BoxFit.cover,
                          ),
                        ),
                        Positioned(
                          bottom: 12,
                          right: 12,
                          child: RotationTransition(
                            turns: _spinCtrl,
                            child: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.black.withOpacity(0.65),
                                border: Border.all(color: kLarkCyan, width: 1.5),
                              ),
                              child: const Icon(Icons.album, color: kLarkCyan, size: 22),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// UYGULAMA KÖKÜ & LARK PLAYER + HEY LUNA İSKELETİ
// ============================================================
class LunaApp extends StatelessWidget {
  const LunaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => LunaState(),
      child: Consumer<LunaState>(
        builder: (context, state, child) {
          return MaterialApp(
            title: 'Luna : music player',
            debugShowCheckedModeBanner: false,
            theme: ThemeData.light().copyWith(
              scaffoldBackgroundColor: const Color(0xFFF2F5FA),
              cardColor: Colors.white,
              colorScheme: const ColorScheme.light(
                primary: Color(0xFF0097B2),
                secondary: Color(0xFF7C4DFF),
              ),
            ),
            darkTheme: ThemeData.dark().copyWith(
              scaffoldBackgroundColor: kLarkDarkBg,
              cardColor: kLarkDarkCard,
              colorScheme: const ColorScheme.dark(
                primary: kLarkCyan,
                secondary: kLarkViolet,
              ),
            ),
            themeMode: state.themeMode,
            home: const LunaMainScreen(),
          );
        },
      ),
    );
  }
}

class LunaMainScreen extends StatefulWidget {
  const LunaMainScreen({super.key});

  @override
  State<LunaMainScreen> createState() => _LunaMainScreenState();
}

class _LunaMainScreenState extends State<LunaMainScreen> {
  // 0: Kütüphane, 1: Çalma Listeleri, 2: Favoriler, 3: Ayarlar
  int _navIndex = 0;

  void _openFullPlayer(BuildContext context) {
    Navigator.of(context).push(
      PageRouteBuilder(
        pageBuilder: (_, animation, __) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.12),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
            child: const LunaFullPlayerScreen(),
          ),
        ),
      ),
    );
  }

  Future<void> _openHeyLunaSongPrompt(BuildContext context, LunaState state) async {
    final controller = TextEditingController();
    final sampleNames = state.library.take(4).map((s) => s.name).toList();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  lunaAlbumArt(null, size: 42, radius: 12, animate: true),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Hey Luna! Şarkı İsteği',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                        Text('Müzik dosyası adına bakıp hemen açayım sahip!',
                            style: TextStyle(fontSize: 12, color: kLarkCyan, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                  const LarkWaveBars(isPlaying: true, count: 6, height: 18),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                autofocus: true,
                textInputAction: TextInputAction.go,
                decoration: InputDecoration(
                  hintText: 'Örn: Şeker Gibi, Ritmi Yakala, dosya adı...',
                  prefixIcon: const Icon(Icons.music_note_rounded, color: kLarkCyan),
                  filled: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: (val) async {
                  if (val.trim().isEmpty) return;
                  final found = await state.playSongBySpokenOrTypedName(val.trim());
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (found != null && context.mounted) {
                    _openFullPlayer(context);
                  }
                },
              ),
              if (sampleNames.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('Kütüphanedeki dosyalardan hızlı seç:',
                    style: TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: sampleNames.map((n) {
                    return ActionChip(
                      label: Text(n, maxLines: 1, overflow: TextOverflow.ellipsis),
                      onPressed: () async {
                        final found = await state.playSongBySpokenOrTypedName(n);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (found != null && context.mounted) {
                          _openFullPlayer(context);
                        }
                      },
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kLarkCyan,
                    foregroundColor: const Color(0xFF061018),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  icon: const Icon(Icons.bolt_rounded),
                  label: const Text('Hemen Bul ve Çal!', style: TextStyle(fontWeight: FontWeight.w800)),
                  onPressed: () async {
                    if (controller.text.trim().isEmpty) return;
                    final found = await state.playSongBySpokenOrTypedName(controller.text.trim());
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (found != null && context.mounted) {
                      _openFullPlayer(context);
                    }
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<LunaState>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pages = [
      LunaLarkHomeLibrary(onOpenFullPlayer: () => _openFullPlayer(context)),
      LunaLarkPlaylists(onOpenFullPlayer: () => _openFullPlayer(context)),
      LunaLarkFavorites(onOpenFullPlayer: () => _openFullPlayer(context)),
      const LunaLarkSettings(),
    ];

    return Scaffold(
      body: Stack(
        children: [
          LarkAmbientGlow(isPlaying: state.isPlaying),
          SafeArea(
            child: Column(
              children: [
                _buildLarkTopBar(context, state, isDark),
                _buildHeyLunaTriggerStrip(context, state, isDark),
                if (state.heyLunaActive)
                  _buildActiveHeyLunaMusicBar(context, state),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: KeyedSubtree(
                      key: ValueKey<int>(_navIndex),
                      child: pages[_navIndex],
                    ),
                  ),
                ),
                if (state.currentSong != null)
                  _buildFloatingLarkMiniPlayer(context, state, isDark),
                _buildLarkBottomBar(context, isDark),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: _navIndex == 0
          ? Padding(
              padding: EdgeInsets.only(bottom: state.currentSong != null ? 132 : 68),
              child: FloatingActionButton(
                tooltip: 'Şarkı Ekle',
                onPressed: () => _addSongDialog(context),
                backgroundColor: kLarkCyan,
                foregroundColor: const Color(0xFF061018),
                elevation: 6,
                child: const Icon(Icons.add_rounded, size: 28),
              ),
            )
          : null,
    );
  }

  Widget _buildHeyLunaTriggerStrip(BuildContext context, LunaState state, bool isDark) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          state.triggerHeyLuna();
          _openHeyLunaSongPrompt(context, state);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: isDark ? kLarkDarkElevated.withOpacity(0.72) : Colors.white,
            border: Border.all(color: kLarkViolet.withOpacity(0.45)),
          ),
          child: Row(
            children: [
              const Icon(Icons.auto_awesome_rounded, color: kLarkCyan, size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '"Hey Luna" de veya dokun — şarkı adını söyle, dosyadan bulup açayım!',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: state.triggerHeyLuna,
                child: const Text('Hey Luna', style: TextStyle(color: kLarkCyan, fontWeight: FontWeight.w800, fontSize: 12)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveHeyLunaMusicBar(BuildContext context, LunaState state) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _openHeyLunaSongPrompt(context, state),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
              colors: [Color(0xFF162744), Color(0xFF2B1B4E)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(color: kLarkCyan, width: 1.4),
            boxShadow: [
              BoxShadow(
                color: kLarkCyan.withOpacity(0.26),
                blurRadius: 18,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Row(
            children: [
              const Icon(Icons.graphic_eq_rounded, color: kLarkCyan, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'LUNA MÜZİK ÇUBUĞU (ŞARKI İSTEMEK İÇİN TIKLA)',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                        color: kLarkCyan,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      state.lunaHypeMessage,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              LarkWaveBars(isPlaying: true, count: 5, height: 18),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 18, color: Colors.white70),
                onPressed: state.dismissHeyLuna,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLarkTopBar(BuildContext context, LunaState state, bool isDark) {
    final titles = ['Luna', 'Listeler', 'Favoriler', 'Ayarlar'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 14, 6),
      child: Row(
        children: [
          lunaAlbumArt(null, size: 36, radius: 11, animate: state.isPlaying),
          const SizedBox(width: 10),
          Text(
            titles[_navIndex],
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(width: 10),
          LarkWaveBars(isPlaying: state.isPlaying, count: 6, height: 15),
          const Spacer(),
          _LarkPillButton(
            icon: Icons.graphic_eq_rounded,
            label: 'Oynatıcı',
            isDark: isDark,
            onTap: () => _openFullPlayer(context),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Ara',
            icon: const Icon(Icons.search_rounded),
            onPressed: () => showSearch(context: context, delegate: LunaSearchDelegate()),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingLarkMiniPlayer(BuildContext context, LunaState state, bool isDark) {
    final song = state.currentSong!;
    final totalSec = math.max(1, state.duration.inSeconds);
    final progress = (state.position.inSeconds / totalSec).clamp(0.0, 1.0);

    return GestureDetector(
      onTap: () => _openFullPlayer(context),
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: isDark ? kLarkDarkElevated.withOpacity(0.96) : Colors.white,
          border: Border.all(
            color: state.isPlaying
                ? kLarkCyan.withOpacity(0.45)
                : Colors.grey.withOpacity(0.22),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.35 : 0.08),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
              child: Row(
                children: [
                  lunaAlbumArt(song, size: 46, radius: 13, animate: state.isPlaying),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          song.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Text(
                              state.isPlaying ? 'Çalıyor' : 'Duraklatıldı',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: state.isPlaying ? kLarkCyan : Colors.amber,
                              ),
                            ),
                            const Text(' • ', style: TextStyle(fontSize: 11, color: Colors.grey)),
                            Expanded(
                              child: Text(
                                song.artist ?? 'Bilinmeyen Sanatçı',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, color: Colors.grey),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: state.isPlaying ? 'Duraklat' : 'Devam Et',
                    icon: Icon(
                      state.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: kLarkCyan,
                      size: 30,
                    ),
                    onPressed: state.togglePlayPause,
                  ),
                  IconButton(
                    tooltip: 'Tamamen Durdur',
                    icon: const Icon(Icons.stop_rounded, color: Colors.redAccent, size: 24),
                    onPressed: state.stopPlayback,
                  ),
                  IconButton(
                    tooltip: 'Sonraki',
                    icon: const Icon(Icons.skip_next_rounded, size: 26),
                    onPressed: state.next,
                  ),
                ],
              ),
            ),
            ClipRRect(
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 2.5,
                backgroundColor: Colors.grey.withOpacity(0.18),
                valueColor: const AlwaysStoppedAnimation<Color>(kLarkCyan),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLarkBottomBar(BuildContext context, bool isDark) {
    final items = [
      (Icons.music_note_rounded, 'Müzik'),
      (Icons.queue_music_rounded, 'Listeler'),
      (Icons.favorite_rounded, 'Favori'),
      (Icons.tune_rounded, 'Ayarlar'),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? kLarkDarkCard.withOpacity(0.95) : Colors.white,
        border: Border(
          top: BorderSide(color: Colors.grey.withOpacity(0.16)),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: List.generate(items.length, (i) {
          final active = _navIndex == i;
          return Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _navIndex = i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 7),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: active ? kLarkCyan.withOpacity(0.14) : Colors.transparent,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      items[i].$1,
                      size: 22,
                      color: active ? kLarkCyan : Colors.grey,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      items[i].$2,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        color: active ? kLarkCyan : Colors.grey,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Future<void> _addSongDialog(BuildContext context) async {
    final state = context.read<LunaState>();
    final audioResult = await FilePicker.pickFiles(type: FileType.audio);
    if (audioResult == null || audioResult.files.isEmpty || audioResult.files.first.path == null) {
      return;
    }

    final audioPath = audioResult.files.first.path!;
    final fileName = audioResult.files.first.name;

    String? albumArtPath;
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 70,
    );
    if (picked != null) albumArtPath = picked.path;

    final nameController = TextEditingController(text: fileName);
    final artistController = TextEditingController(text: 'Bilinmeyen Sanatçı');
    final albumController = TextEditingController();
    final genreController = TextEditingController();

    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Şarkı Bilgileri'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameController, decoration: const InputDecoration(labelText: 'Şarkı Adı')),
              TextField(controller: artistController, decoration: const InputDecoration(labelText: 'Sanatçı')),
              TextField(controller: albumController, decoration: const InputDecoration(labelText: 'Albüm')),
              TextField(controller: genreController, decoration: const InputDecoration(labelText: 'Tür')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          ElevatedButton(
            onPressed: () async {
              final song = Song(
                path: audioPath,
                name: nameController.text.isEmpty ? fileName : nameController.text,
                artist: artistController.text.isEmpty ? 'Bilinmeyen Sanatçı' : artistController.text,
                album: albumController.text.isEmpty ? null : albumController.text,
                genre: genreController.text.isEmpty ? null : genreController.text,
                albumArtPath: albumArtPath,
                addedAt: DateTime.now().toIso8601String(),
              );
              await state.addSongToLibrary(song, autoPlayNew: true);
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Şarkı eklendi ve çalınıyor')),
                );
              }
            },
            child: const Text('Kaydet ve Çal'),
          ),
        ],
      ),
    );
  }
}

class _LarkPillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isDark;
  final VoidCallback onTap;

  const _LarkPillButton({
    required this.icon,
    required this.label,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(99),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: isDark ? kLarkDarkElevated : Colors.grey.shade200,
          border: Border.all(color: kLarkCyan.withOpacity(0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: kLarkCyan),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// LARK PLAYER TAM EKRAN OYNATICI (NOW PLAYING)
// ============================================================
class LunaFullPlayerScreen extends StatelessWidget {
  const LunaFullPlayerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<LunaState>();
    final song = state.currentSong;
    final maxSec = math.max(1.0, state.duration.inSeconds.toDouble());
    final curSec = state.position.inSeconds.toDouble().clamp(0.0, maxSec);

    return Scaffold(
      body: Stack(
        children: [
          LarkAmbientGlow(isPlaying: state.isPlaying),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
                        onPressed: () => Navigator.pop(context),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            const Text(
                              'ŞİMDİ ÇALINIYOR',
                              style: TextStyle(
                                fontSize: 11,
                                letterSpacing: 1.4,
                                fontWeight: FontWeight.w700,
                                color: Colors.grey,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              song?.album ?? 'Luna Müzik',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Sıra Listesi',
                        icon: const Icon(Icons.queue_music_rounded),
                        onPressed: () => _showQueueSheet(context, state),
                      ),
                    ],
                  ),
                  const Spacer(),
                  LarkStageArtwork(song: song, isPlaying: state.isPlaying),
                  const SizedBox(height: 18),
                  LarkWaveBars(isPlaying: state.isPlaying, count: 24, height: 26),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              song?.name ?? 'Şarkı Seçilmedi',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              song?.artist ?? 'Bilinmeyen Sanatçı',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14, color: Colors.grey),
                            ),
                          ],
                        ),
                      ),
                      if (song?.id != null)
                        IconButton(
                          icon: Icon(
                            song!.isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                            color: song.isFavorite ? kLarkPink : Colors.grey,
                            size: 28,
                          ),
                          onPressed: () => state.toggleFavoriteSong(song.id!, !song.isFavorite),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Slider(
                    min: 0,
                    max: maxSec,
                    value: curSec.clamp(0.0, maxSec),
                    activeColor: kLarkCyan,
                    inactiveColor: Colors.grey.withOpacity(0.25),
                    onChangeStart: (_) => state.beginSeek(),
                    onChanged: (v) => state.previewSeek(Duration(seconds: v.toInt())),
                    onChangeEnd: (v) => state.seek(Duration(seconds: v.toInt())),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(formatDuration(state.position), style: const TextStyle(fontSize: 12, color: Colors.grey)),
                        Text(
                          state.isPlaying ? 'Çalıyor' : 'Duraklatıldı / Hazır',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: state.isPlaying ? kLarkCyan : Colors.amber,
                          ),
                        ),
                        Text(formatDuration(state.duration), style: const TextStyle(fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Önceki',
                        icon: const Icon(Icons.skip_previous_rounded, size: 36),
                        onPressed: state.previous,
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: state.togglePlayPause,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                              colors: [kLarkCyan, Color(0xFF00B8D4)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: kLarkCyan.withOpacity(state.isPlaying ? 0.45 : 0.18),
                                blurRadius: 22,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: Icon(
                            state.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: const Color(0xFF061018),
                            size: 38,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      IconButton(
                        tooltip: 'Tamamen Durdur',
                        icon: const Icon(Icons.stop_circle_rounded, size: 36, color: Colors.redAccent),
                        onPressed: state.stopPlayback,
                      ),
                      const SizedBox(width: 10),
                      IconButton(
                        tooltip: 'Sonraki',
                        icon: const Icon(Icons.skip_next_rounded, size: 36),
                        onPressed: state.next,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      color: Theme.of(context).cardColor.withOpacity(0.85),
                      border: Border.all(color: Colors.grey.withOpacity(0.15)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        IconButton(
                          tooltip: 'Karıştır',
                          icon: Icon(
                            Icons.shuffle_rounded,
                            color: state.isShuffle ? kLarkCyan : Colors.grey,
                          ),
                          onPressed: state.toggleShuffle,
                        ),
                        IconButton(
                          tooltip: 'Tekrar',
                          icon: Icon(
                            state.repeatMode == RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                            color: state.repeatMode != RepeatMode.none ? kLarkCyan : Colors.grey,
                          ),
                          onPressed: state.cycleRepeat,
                        ),
                        TextButton(
                          onPressed: () => _speedSheet(context, state),
                          child: Text(
                            '${state.speed.toStringAsFixed(1)}x',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: kLarkCyan),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Uyku Zamanlayıcısı',
                          icon: Icon(
                            Icons.bedtime_rounded,
                            color: state.sleepSecondsLeft > 0 ? Colors.orange : Colors.grey,
                          ),
                          onPressed: () => _sleepSheet(context, state),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.volume_down_rounded, size: 20, color: Colors.grey),
                      Expanded(
                        child: Slider(
                          value: state.volume,
                          min: 0,
                          max: 1,
                          divisions: 20,
                          activeColor: kLarkCyan,
                          onChanged: state.setVolume,
                        ),
                      ),
                      const Icon(Icons.volume_up_rounded, size: 20, color: Colors.grey),
                    ],
                  ),
                  const Spacer(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showQueueSheet(BuildContext context, LunaState state) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                Text('Sıradaki Şarkılar (${state.queue.length})',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const Spacer(),
                if (state.queue.isNotEmpty)
                  TextButton(
                    onPressed: () {
                      state.clearQueue();
                      Navigator.pop(context);
                    },
                    child: const Text('Temizle', style: TextStyle(color: Colors.redAccent)),
                  ),
              ],
            ),
            const Divider(),
            Expanded(
              child: state.queue.isEmpty
                  ? const Center(child: Text('Sıra boş'))
                  : ListView.builder(
                      itemCount: state.queue.length,
                      itemBuilder: (ctx, i) {
                        final item = state.queue[i];
                        final active = i == state.currentIndex;
                        return ListTile(
                          leading: lunaAlbumArt(item, size: 42, radius: 10, animate: active && state.isPlaying),
                          title: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: active ? FontWeight.bold : FontWeight.normal,
                              color: active ? kLarkCyan : null,
                            ),
                          ),
                          subtitle: Text(item.artist ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => state.removeFromQueue(i),
                          ),
                          onTap: () {
                            state.playQueue(state.queue, index: i);
                            Navigator.pop(context);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _speedSheet(BuildContext context, LunaState state) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Oynatma Hızı: ${state.speed.toStringAsFixed(1)}x',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            Slider(
              value: state.speed,
              min: 0.5,
              max: 2.0,
              divisions: 15,
              activeColor: kLarkCyan,
              onChanged: state.setSpeed,
            ),
          ],
        ),
      ),
    );
  }

  void _sleepSheet(BuildContext context, LunaState state) {
    int mins = 15;
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Uyku Zamanlayıcısı', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text('$mins dakika sonra durdur'),
              Slider(
                value: mins.toDouble(),
                min: 5,
                max: 120,
                divisions: 23,
                activeColor: kLarkCyan,
                onChanged: (v) => setModalState(() => mins = v.toInt()),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (state.sleepSecondsLeft > 0)
                    TextButton(
                      onPressed: () {
                        state.cancelSleepTimer();
                        Navigator.pop(context);
                      },
                      child: const Text('İptal Et'),
                    ),
                  ElevatedButton(
                    onPressed: () {
                      state.startSleepTimer(mins);
                      Navigator.pop(context);
                    },
                    child: const Text('Başlat'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// LARK PLAYER KÜTÜPHANE & SEKMELER
// ============================================================
class LunaLarkHomeLibrary extends StatelessWidget {
  final VoidCallback onOpenFullPlayer;
  const LunaLarkHomeLibrary({super.key, required this.onOpenFullPlayer});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<LunaState>();

    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          if (state.library.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              child: Row(
                children: [
                  Expanded(
                    child: _LarkActionBanner(
                      icon: Icons.play_arrow_rounded,
                      title: 'Tümünü Çal (${state.library.length})',
                      gradient: const [Color(0xFF00B8D4), Color(0xFF00E5FF)],
                      textColor: const Color(0xFF061018),
                      onTap: () {
                        state.playQueue(state.library, index: 0);
                        onOpenFullPlayer();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _LarkActionBanner(
                      icon: Icons.shuffle_rounded,
                      title: 'Karışık Çal',
                      gradient: const [Color(0xFF5E35B1), Color(0xFF7C4DFF)],
                      textColor: Colors.white,
                      onTap: () {
                        if (!state.isShuffle) state.toggleShuffle();
                        final idx = math.Random().nextInt(state.library.length);
                        state.playQueue(state.library, index: idx);
                        onOpenFullPlayer();
                      },
                    ),
                  ),
                ],
              ),
            ),
          const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorColor: kLarkCyan,
            labelColor: kLarkCyan,
            tabs: [
              Tab(text: 'Şarkılar'),
              Tab(text: 'Sanatçılar'),
              Tab(text: 'Albümler'),
              Tab(text: 'Türler'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _LarkSongsTab(onOpenFullPlayer: onOpenFullPlayer),
                _LarkGroupedTab(mode: 'artist', onOpenFullPlayer: onOpenFullPlayer),
                _LarkGroupedTab(mode: 'album', onOpenFullPlayer: onOpenFullPlayer),
                _LarkGroupedTab(mode: 'genre', onOpenFullPlayer: onOpenFullPlayer),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LarkActionBanner extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<Color> gradient;
  final Color textColor;
  final VoidCallback onTap;

  const _LarkActionBanner({
    required this.icon,
    required this.title,
    required this.gradient,
    required this.textColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(colors: gradient),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: textColor, size: 20),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: textColor, fontWeight: FontWeight.w800, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LarkSongsTab extends StatelessWidget {
  final VoidCallback onOpenFullPlayer;
  const _LarkSongsTab({required this.onOpenFullPlayer});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<LunaState>();
    if (state.library.isEmpty) {
      return const Center(
        child: Text('Kütüphanede şarkı yok. Sağ alttaki + ile şarkı ekle.',
            style: TextStyle(color: Colors.grey)),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      itemCount: state.library.length,
      itemBuilder: (context, index) {
        final s = state.library[index];
        final isCurrent = state.currentSong?.id == s.id && state.currentSong?.path == s.path;
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: isCurrent ? kLarkCyan.withOpacity(0.11) : Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isCurrent ? kLarkCyan.withOpacity(0.45) : Colors.grey.withOpacity(0.12),
            ),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            leading: lunaAlbumArt(s, size: 48, radius: 13, animate: isCurrent && state.isPlaying),
            title: Text(
              s.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                color: isCurrent ? kLarkCyan : null,
              ),
            ),
            subtitle: Text(
              '${s.artist ?? 'Bilinmeyen'} • ${s.album ?? 'Albüm Yok'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (s.id != null)
                  IconButton(
                    icon: Icon(
                      s.isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                      color: s.isFavorite ? kLarkPink : Colors.grey,
                    ),
                    onPressed: () => state.toggleFavoriteSong(s.id!, !s.isFavorite),
                  ),
                IconButton(
                  tooltip: 'Sıraya Ekle',
                  icon: const Icon(Icons.playlist_add_rounded, color: kLarkCyan),
                  onPressed: () => state.addToQueue(s),
                ),
              ],
            ),
            onTap: () {
              state.playQueue(state.library, index: index);
              onOpenFullPlayer();
            },
          ),
        );
      },
    );
  }
}

class _LarkGroupedTab extends StatelessWidget {
  final String mode;
  final VoidCallback onOpenFullPlayer;
  const _LarkGroupedTab({required this.mode, required this.onOpenFullPlayer});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<LunaState>();
    final groups = <String, List<Song>>{};
    for (final s in state.library) {
      final key = switch (mode) {
        'artist' => s.artist ?? 'Bilinmeyen Sanatçı',
        'album' => s.album ?? 'Albüm Yok',
        _ => s.genre ?? 'Tür Yok',
      };
      groups.putIfAbsent(key, () => []).add(s);
    }

    final keys = groups.keys.toList()..sort();
    if (keys.isEmpty) {
      return const Center(child: Text('Kayıt bulunamadı', style: TextStyle(color: Colors.grey)));
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      itemCount: keys.length,
      itemBuilder: (context, index) {
        final k = keys[index];
        final list = groups[k]!;
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(16),
          ),
          child: ListTile(
            leading: lunaAlbumArt(list.first, size: 46, radius: 12),
            title: Text(k, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${list.length} şarkı', style: const TextStyle(fontSize: 12, color: Colors.grey)),
            trailing: const Icon(Icons.play_circle_fill_rounded, color: kLarkCyan, size: 30),
            onTap: () {
              state.playQueue(list, index: 0);
              onOpenFullPlayer();
            },
          ),
        );
      },
    );
  }
}

// ============================================================
// ÇALMA LİSTELERİ
// ============================================================
class LunaLarkPlaylists extends StatelessWidget {
  final VoidCallback onOpenFullPlayer;
  const LunaLarkPlaylists({super.key, required this.onOpenFullPlayer});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<LunaState>();
    return FutureBuilder<List<Playlist>>(
      future: state.getPlaylists(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final playlists = snapshot.data!;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
              child: Row(
                children: [
                  const Text('Çalma Listelerin', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  ElevatedButton.icon(
                    onPressed: () => _createPlaylistDialog(context, state),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Yeni Liste'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: playlists.isEmpty
                  ? const Center(child: Text('Henüz çalma listesi yok', style: TextStyle(color: Colors.grey)))
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: playlists.length,
                      itemBuilder: (context, index) {
                        final p = playlists[index];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: Theme.of(context).cardColor,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFF1E293B),
                              child: Icon(Icons.queue_music_rounded, color: kLarkCyan),
                            ),
                            title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                              onPressed: () => state.deletePlaylist(p.id!),
                            ),
                            onTap: () => _viewPlaylist(context, state, p.id!, p.name),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  static void _createPlaylistDialog(BuildContext context, LunaState state) {
    final c = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Yeni Çalma Listesi'),
        content: TextField(controller: c, decoration: const InputDecoration(hintText: 'Liste adı')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          ElevatedButton(
            onPressed: () async {
              if (c.text.trim().isNotEmpty) {
                await state.createPlaylist(c.text.trim());
                if (ctx.mounted) Navigator.pop(ctx);
              }
            },
            child: const Text('Oluştur'),
          ),
        ],
      ),
    );
  }

  void _viewPlaylist(BuildContext context, LunaState state, int playlistId, String name) async {
    final songs = await state.getPlaylistSongs(playlistId);
    if (!context.mounted) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const Divider(),
            Expanded(
              child: songs.isEmpty
                  ? const Center(child: Text('Liste boş', style: TextStyle(color: Colors.grey)))
                  : ListView.builder(
                      itemCount: songs.length,
                      itemBuilder: (_, i) {
                        final s = songs[i];
                        return ListTile(
                          leading: lunaAlbumArt(s, size: 42, radius: 10),
                          title: Text(s.name),
                          onTap: () {
                            state.playQueue(songs, index: i);
                            Navigator.pop(ctx);
                            onOpenFullPlayer();
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// FAVORİLER
// ============================================================
class LunaLarkFavorites extends StatelessWidget {
  final VoidCallback onOpenFullPlayer;
  const LunaLarkFavorites({super.key, required this.onOpenFullPlayer});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<LunaState>();
    return FutureBuilder<List<Song>>(
      future: state.getFavorites(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final favs = snapshot.data!;
        if (favs.isEmpty) {
          return const Center(child: Text('Henüz beğenilen şarkı yok', style: TextStyle(color: Colors.grey)));
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
          itemCount: favs.length,
          itemBuilder: (context, index) {
            final s = favs[index];
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(16),
              ),
              child: ListTile(
                leading: lunaAlbumArt(s, size: 46, radius: 12),
                title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(s.artist ?? 'Bilinmeyen Sanatçı', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                trailing: const Icon(Icons.play_circle_fill_rounded, color: kLarkPink, size: 30),
                onTap: () {
                  state.playQueue(favs, index: index);
                  onOpenFullPlayer();
                },
              ),
            );
          },
        );
      },
    );
  }
}

// ============================================================
// AYARLAR
// ============================================================
class LunaLarkSettings extends StatelessWidget {
  const LunaLarkSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<LunaState>();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _LarkCard(
          child: SwitchListTile(
            title: const Text('Açılışta Otomatik Oynat', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Kütüphanedeki müziği otomatik başlatır'),
            value: state.autoPlayOnLaunch,
            onChanged: state.setAutoPlayOnLaunch,
          ),
        ),
        _LarkCard(
          child: SwitchListTile(
            title: const Text('Karanlık Tema', style: TextStyle(fontWeight: FontWeight.w700)),
            value: state.themeMode == ThemeMode.dark,
            onChanged: (v) => state.setTheme(v ? ThemeMode.dark : ThemeMode.light),
          ),
        ),
        _LarkCard(
          child: ListTile(
            title: const Text('Hakkında', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Luna : Lark Vibe Music Player v1.4.0'),
            trailing: const Icon(Icons.info_outline_rounded, color: kLarkCyan),
            onTap: () => showAboutDialog(
              context: context,
              applicationName: 'Luna : music player',
              applicationVersion: '1.4.0',
            ),
          ),
        ),
      ],
    );
  }
}

class _LarkCard extends StatelessWidget {
  final Widget child;
  const _LarkCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(18),
      ),
      child: child,
    );
  }
}

// ============================================================
// ARAMA
// ============================================================
class LunaSearchDelegate extends SearchDelegate {
  @override
  List<Widget> buildActions(BuildContext context) => [
        IconButton(icon: const Icon(Icons.clear), onPressed: () => query = ''),
      ];

  @override
  Widget buildLeading(BuildContext context) => IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => close(context, null),
      );

  @override
  Widget buildResults(BuildContext context) {
    final state = context.read<LunaState>();
    final q = query.toLowerCase();
    final results = state.library
        .where((s) =>
            s.name.toLowerCase().contains(q) ||
            (s.artist ?? '').toLowerCase().contains(q) ||
            (s.album ?? '').toLowerCase().contains(q))
        .toList();
    return ListView.builder(
      itemCount: results.length,
      itemBuilder: (context, index) {
        final s = results[index];
        return ListTile(
          leading: lunaAlbumArt(s, size: 42, radius: 10),
          title: Text(s.name),
          subtitle: Text(s.artist ?? 'Bilinmeyen Sanatçı'),
          onTap: () => state.playQueue(results, index: index),
        );
      },
    );
  }

  @override
  Widget buildSuggestions(BuildContext context) => const Center(child: Text('Şarkı veya sanatçı ara'));
}
