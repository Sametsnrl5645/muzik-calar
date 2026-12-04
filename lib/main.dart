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
// UYGULAMA DURUMU (LARK PLAYER TARZI TAM KONTROL + OTOMATİK OYNATMA)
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

  LunaState() {
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    await _loadSettings();
    await _initPlayer();
    await _loadLibrary();
  }

  Future<void> _initPlayer() async {
    // Lark Player tarzı kilit ekranı ve bildirim çubuğu entegrasyonu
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
              AVAudioSessionOptions.allowBluetoothA2dp,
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

  // Gerçek DURAKLATMA (şarkıyı başa sarmadan mevcut konumda tutar)
  Future<void> pause() async {
    if (currentSong == null) return;
    await _player.pause();
    _isPlaying = false;
    notifyListeners();
  }

  // Duraklatılan yerden DEVAM ET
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

  // Gerçek DURDURMA (oynatmayı tamamen durdurur ve konumu 00:00 yapar)
  Future<void> stopPlayback() async {
    await _player.stop();
    _position = Duration.zero;
    _isPlaying = false;
    notifyListeners();
  }

  // Ana oynat/duraklat butonu: şarkı başa sarılmadan duraklatır veya devam eder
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
// LARK PLAYER TARZI ANİMASYONLU BİLEŞENLER
// ============================================================
String formatDuration(Duration d) {
  final safeSeconds = d.inSeconds < 0 ? 0 : d.inSeconds;
  final m = (safeSeconds ~/ 60).remainder(60).toString().padLeft(2, '0');
  final s = safeSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
}

class LarkAnimatedBackdrop extends StatefulWidget {
  final bool isPlaying;
  final Color accentColor;
  const LarkAnimatedBackdrop({
    super.key,
    required this.isPlaying,
    required this.accentColor,
  });

  @override
  State<LarkAnimatedBackdrop> createState() => _LarkAnimatedBackdropState();
}

class _LarkAnimatedBackdropState extends State<LarkAnimatedBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 9));
    if (widget.isPlaying) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant LarkAnimatedBackdrop oldWidget) {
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
        final dx1 = math.sin(t) * 65;
        final dy1 = math.cos(t * 0.8) * 45;
        final dx2 = math.cos(t * 1.1) * 70;
        final dy2 = math.sin(t * 0.9) * 55;

        return Stack(
          fit: StackFit.expand,
          children: [
            Transform.translate(
              offset: Offset(dx1, dy1),
              child: Align(
                alignment: Alignment.topLeft,
                child: Container(
                  width: 240,
                  height: 240,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        widget.accentColor.withOpacity(widget.isPlaying ? 0.24 : 0.11),
                        widget.accentColor.withOpacity(0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Transform.translate(
              offset: Offset(dx2, dy2),
              child: Align(
                alignment: Alignment.bottomRight,
                child: Container(
                  width: 270,
                  height: 270,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        const Color(0xFFEC4899).withOpacity(widget.isPlaying ? 0.20 : 0.08),
                        const Color(0xFFEC4899).withOpacity(0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class LarkEqualizerBars extends StatefulWidget {
  final bool isPlaying;
  final Color color;
  final int barCount;
  final double height;

  const LarkEqualizerBars({
    super.key,
    required this.isPlaying,
    this.color = const Color(0xFF38BDF8),
    this.barCount = 18,
    this.height = 28,
  });

  @override
  State<LarkEqualizerBars> createState() => _LarkEqualizerBarsState();
}

class _LarkEqualizerBarsState extends State<LarkEqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
    if (widget.isPlaying) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant LarkEqualizerBars oldWidget) {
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
        final phase = _ctrl.value * 2 * math.pi;
        return SizedBox(
          height: widget.height,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(widget.barCount, (i) {
              final wave = widget.isPlaying
                  ? (0.25 + 0.75 * ((math.sin(phase * 2 + i * 0.65) + 1) / 2))
                  : 0.22;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 110),
                margin: const EdgeInsets.symmetric(horizontal: 2),
                width: 4,
                height: (widget.height * wave).clamp(5.0, widget.height),
                decoration: BoxDecoration(
                  color: widget.color.withOpacity(widget.isPlaying ? 0.95 : 0.45),
                  borderRadius: BorderRadius.circular(99),
                ),
              );
            }),
          ),
        );
      },
    );
  }
}

class LarkVinylDisc extends StatefulWidget {
  final Song? song;
  final bool isPlaying;
  final double size;

  const LarkVinylDisc({
    super.key,
    required this.song,
    required this.isPlaying,
    this.size = 185,
  });

  @override
  State<LarkVinylDisc> createState() => _LarkVinylDiscState();
}

class _LarkVinylDiscState extends State<LarkVinylDisc>
    with TickerProviderStateMixin {
  late final AnimationController _spinCtrl;
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    if (widget.isPlaying) {
      _spinCtrl.repeat();
      _pulseCtrl.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant LarkVinylDisc oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying) {
      if (!_spinCtrl.isAnimating) _spinCtrl.repeat();
      if (!_pulseCtrl.isAnimating) _pulseCtrl.repeat(reverse: true);
    } else {
      if (_spinCtrl.isAnimating) _spinCtrl.stop();
      if (_pulseCtrl.isAnimating) _pulseCtrl.stop();
    }
  }

  @override
  void dispose() {
    _spinCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasArt = widget.song != null &&
        widget.song!.albumArtPath != null &&
        File(widget.song!.albumArtPath!).existsSync();

    return AnimatedBuilder(
      animation: Listenable.merge([_spinCtrl, _pulseCtrl]),
      builder: (context, _) {
        final scale = widget.isPlaying ? (1.0 + _pulseCtrl.value * 0.04) : 1.0;
        return Transform.scale(
          scale: scale,
          child: Container(
            width: widget.size + 24,
            height: widget.size + 24,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF38BDF8).withOpacity(widget.isPlaying ? 0.35 : 0.12),
                  blurRadius: widget.isPlaying ? 28 : 12,
                  spreadRadius: widget.isPlaying ? 3 : 0,
                ),
              ],
            ),
            child: RotationTransition(
              turns: _spinCtrl,
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFF38BDF8).withOpacity(0.45),
                    width: 2.5,
                  ),
                  image: hasArt
                      ? DecorationImage(
                          image: FileImage(File(widget.song!.albumArtPath!)),
                          fit: BoxFit.cover,
                        )
                      : null,
                  color: hasArt ? null : const Color(0xFF1E293B),
                ),
                child: hasArt
                    ? Center(
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF0F172A),
                            border: Border.all(color: const Color(0xFF38BDF8), width: 2),
                          ),
                        ),
                      )
                    : Center(
                        child: Text(
                          widget.song?.name.isNotEmpty == true
                              ? widget.song!.name[0].toUpperCase()
                              : 'L',
                          style: TextStyle(
                            color: const Color(0xFF38BDF8),
                            fontSize: widget.size / 3.2,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}

Widget lunaAlbumArt(Song? song, {double size = 48, bool animate = false}) {
  final hasArt = song != null &&
      song.albumArtPath != null &&
      File(song.albumArtPath!).existsSync();

  return AnimatedContainer(
    duration: const Duration(milliseconds: 250),
    width: size,
    height: size,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(size * 0.28),
      gradient: hasArt
          ? null
          : LinearGradient(
              colors: [
                const Color(0xFF38BDF8).withOpacity(0.28),
                const Color(0xFF818CF8).withOpacity(0.24),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
      image: hasArt
          ? DecorationImage(
              image: FileImage(File(song.albumArtPath!)),
              fit: BoxFit.cover,
            )
          : null,
      boxShadow: animate
          ? [
              BoxShadow(
                color: const Color(0xFF38BDF8).withOpacity(0.35),
                blurRadius: 12,
              ),
            ]
          : null,
    ),
    child: hasArt
        ? null
        : Center(
            child: Text(
              song?.name.isNotEmpty == true ? song!.name[0].toUpperCase() : 'L',
              style: TextStyle(
                color: const Color(0xFF38BDF8),
                fontSize: size * 0.42,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
  );
}

// ============================================================
// UYGULAMA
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
              scaffoldBackgroundColor: const Color(0xFFF3F6FB),
              cardColor: Colors.white,
              colorScheme: const ColorScheme.light(
                primary: Color(0xFF0284C7),
                secondary: Color(0xFFEC4899),
              ),
            ),
            darkTheme: ThemeData.dark().copyWith(
              scaffoldBackgroundColor: const Color(0xFF0B1120),
              cardColor: const Color(0xFF151F32),
              colorScheme: const ColorScheme.dark(
                primary: Color(0xFF38BDF8),
                secondary: Color(0xFFF472B6),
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
  int _selectedIndex = 0;

  final List<Widget> _pages = [
    const LunaNowPlaying(),
    const LunaLibrary(),
    const LunaPlaylists(),
    const LunaFavorites(),
    const LunaSettings(),
  ];

  @override
  Widget build(BuildContext context) {
    final state = context.watch<LunaState>();
    final song = state.currentSong;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Luna : Lark Vibe'),
            const SizedBox(width: 8),
            LarkEqualizerBars(
              isPlaying: state.isPlaying,
              barCount: 5,
              height: 16,
            ),
          ],
        ),
        centerTitle: true,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () => showSearch(context: context, delegate: LunaSearchDelegate()),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: child,
              ),
              child: KeyedSubtree(
                key: ValueKey<int>(_selectedIndex),
                child: _pages[_selectedIndex],
              ),
            ),
          ),
          // Alt mini bar: sekme değiştirirken bile şarkı durumu her an görünür ve kontrol edilir
          if (_selectedIndex != 0 && song != null)
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: const Color(0xFF38BDF8).withOpacity(state.isPlaying ? 0.5 : 0.2),
                ),
              ),
              child: Row(
                children: [
                  lunaAlbumArt(song, size: 42, animate: state.isPlaying),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _selectedIndex = 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            song.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            state.isPlaying ? 'Çalıyor' : 'Duraklatıldı',
                            style: TextStyle(
                              fontSize: 12,
                              color: state.isPlaying ? const Color(0xFF38BDF8) : Colors.amber,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: state.isPlaying ? 'Duraklat' : 'Devam Et',
                    icon: Icon(
                      state.isPlaying ? Icons.pause_circle_filled : Icons.play_circle_filled,
                      color: const Color(0xFF38BDF8),
                      size: 34,
                    ),
                    onPressed: state.togglePlayPause,
                  ),
                  IconButton(
                    tooltip: 'Tamamen Durdur',
                    icon: const Icon(Icons.stop_circle_outlined, color: Colors.redAccent),
                    onPressed: state.stopPlayback,
                  ),
                  IconButton(
                    tooltip: 'Sonraki',
                    icon: const Icon(Icons.skip_next),
                    onPressed: state.next,
                  ),
                ],
              ),
            ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (i) => setState(() => _selectedIndex = i),
        backgroundColor: Theme.of(context).cardColor,
        indicatorColor: const Color(0xFF38BDF8),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.play_circle), label: 'Oynatıcı'),
          NavigationDestination(icon: Icon(Icons.library_music), label: 'Kütüphane'),
          NavigationDestination(icon: Icon(Icons.list), label: 'Çalma Listeleri'),
          NavigationDestination(icon: Icon(Icons.favorite), label: 'Favoriler'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Ayarlar'),
        ],
      ),
      floatingActionButton: _selectedIndex == 0 || _selectedIndex == 1
          ? FloatingActionButton.extended(
              onPressed: () => _addSongBottomSheet(context),
              icon: const Icon(Icons.add),
              label: const Text('Şarkı Ekle'),
              backgroundColor: const Color(0xFF38BDF8),
              foregroundColor: const Color(0xFF0F172A),
            )
          : null,
    );
  }

  Future<void> _addSongBottomSheet(BuildContext context) async {
    final state = context.read<LunaState>();
    final audioResult = await FilePicker.pickFiles(
      type: FileType.audio,
    );
    if (audioResult.isEmpty || audioResult.first.path == null) {
      return;
    }

    final audioPath = audioResult.first.path!;
    final fileName = audioResult.first.name;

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
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Şarkı eklendi ve otomatik oynatılıyor')),
              );
            },
            child: const Text('Kaydet ve Çal'),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// OYNATICI (LARK PLAYER TARZI ANİMASYONLU + DURAKLAT & DURDUR AYRI)
// ============================================================
class LunaNowPlaying extends StatelessWidget {
  const LunaNowPlaying({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<LunaState>(
      builder: (context, state, child) {
        final song = state.currentSong;
        final maxSec = math.max(1.0, state.duration.inSeconds.toDouble());
        final curSec = state.position.inSeconds.toDouble().clamp(0.0, maxSec);

        return Stack(
          children: [
            LarkAnimatedBackdrop(
              isPlaying: state.isPlaying,
              accentColor: const Color(0xFF38BDF8),
            ),
            Column(
              children: [
                Expanded(
                  flex: 3,
                  child: Center(
                    child: song == null
                        ? const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.music_note, size: 80, color: Color(0xFF38BDF8)),
                              SizedBox(height: 16),
                              Text('Şarkı yok', style: TextStyle(fontSize: 18, color: Colors.grey)),
                            ],
                          )
                        : SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                LarkVinylDisc(
                                  song: song,
                                  isPlaying: state.isPlaying,
                                  size: 164,
                                ),
                                const SizedBox(height: 14),
                                LarkEqualizerBars(
                                  isPlaying: state.isPlaying,
                                  barCount: 22,
                                  height: 24,
                                ),
                                const SizedBox(height: 12),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  child: Text(
                                    song.name,
                                    key: ValueKey<String>('${song.id}_${song.name}'),
                                    style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  song.artist ?? 'Bilinmeyen Sanatçı',
                                  style: const TextStyle(color: Colors.grey),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  song.album ?? 'Albüm Bilinmiyor',
                                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                                ),
                                if (song.genre != null) ...[
                                  const SizedBox(height: 8),
                                  Chip(
                                    label: Text(song.genre!),
                                    backgroundColor: const Color(0xFF38BDF8).withOpacity(0.18),
                                  ),
                                ],
                              ],
                            ),
                          ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(formatDuration(state.position), style: const TextStyle(color: Colors.grey)),
                          Text(
                            state.isPlaying ? 'Çalıyor' : 'Duraklatıldı / Hazır',
                            style: TextStyle(
                              fontSize: 12,
                              color: state.isPlaying ? const Color(0xFF38BDF8) : Colors.amber,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(formatDuration(state.duration), style: const TextStyle(color: Colors.grey)),
                        ],
                      ),
                      Slider(
                        min: 0,
                        max: maxSec,
                        value: curSec.clamp(0.0, maxSec),
                        onChangeStart: (_) => state.beginSeek(),
                        onChanged: (v) => state.previewSeek(Duration(seconds: v.toInt())),
                        onChangeEnd: (v) => state.seek(Duration(seconds: v.toInt())),
                        activeColor: const Color(0xFF38BDF8),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                // Duraklat/Oynat + Ayrı Durdur butonu
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Önceki',
                      icon: const Icon(Icons.skip_previous, size: 32),
                      onPressed: state.previous,
                    ),
                    const SizedBox(width: 12),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      decoration: BoxDecoration(
                        color: const Color(0xFF38BDF8),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF38BDF8).withOpacity(state.isPlaying ? 0.55 : 0.2),
                            blurRadius: state.isPlaying ? 18 : 8,
                            spreadRadius: state.isPlaying ? 2 : 0,
                          ),
                        ],
                      ),
                      child: IconButton(
                        tooltip: state.isPlaying ? 'Duraklat' : 'Devam Et',
                        icon: Icon(
                          state.isPlaying ? Icons.pause : Icons.play_arrow,
                          color: const Color(0xFF0F172A),
                          size: 36,
                        ),
                        onPressed: state.togglePlayPause,
                      ),
                    ),
                    const SizedBox(width: 12),
                    IconButton(
                      tooltip: 'Tamamen Durdur (Başa Al)',
                      icon: const Icon(Icons.stop_circle_outlined, size: 32, color: Colors.redAccent),
                      onPressed: state.stopPlayback,
                    ),
                    const SizedBox(width: 12),
                    IconButton(
                      tooltip: 'Sonraki',
                      icon: const Icon(Icons.skip_next, size: 32),
                      onPressed: state.next,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Karıştır',
                      icon: Icon(
                        state.isShuffle ? Icons.shuffle : Icons.shuffle_outlined,
                        color: state.isShuffle ? const Color(0xFF38BDF8) : Colors.grey,
                      ),
                      onPressed: state.toggleShuffle,
                    ),
                    const SizedBox(width: 24),
                    IconButton(
                      tooltip: 'Tekrar Modu',
                      icon: Icon(
                        state.repeatMode == RepeatMode.one ? Icons.repeat_one : Icons.repeat,
                        color: state.repeatMode != RepeatMode.none ? const Color(0xFF38BDF8) : Colors.grey,
                      ),
                      onPressed: state.cycleRepeat,
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 36),
                  child: Row(
                    children: [
                      const Icon(Icons.volume_up, color: Colors.grey),
                      Expanded(
                        child: Slider(
                          value: state.volume,
                          min: 0,
                          max: 1,
                          divisions: 20,
                          activeColor: const Color(0xFF38BDF8),
                          onChanged: state.setVolume,
                        ),
                      ),
                    ],
                  ),
                ),
                if (state.sleepSecondsLeft > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 36),
                    child: Row(
                      children: [
                        const Icon(Icons.timer, color: Colors.orange),
                        const SizedBox(width: 8),
                        Text(
                          'Uyku zamanlayıcısı: ${state.sleepSecondsLeft} sn',
                          style: const TextStyle(color: Colors.orange),
                        ),
                        const Spacer(),
                        TextButton(onPressed: state.cancelSleepTimer, child: const Text('İptal')),
                      ],
                    ),
                  ),
                Expanded(
                  flex: 2,
                  child: state.queue.isEmpty
                      ? const Center(child: Text('Sıra boş', style: TextStyle(color: Colors.grey)))
                      : ListView.builder(
                          itemCount: state.queue.length,
                          itemBuilder: (context, index) {
                            final s = state.queue[index];
                            final isActive = index == state.currentIndex;
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              color: isActive
                                  ? const Color(0xFF38BDF8).withOpacity(0.16)
                                  : Colors.transparent,
                              child: ListTile(
                                leading: lunaAlbumArt(s, size: 42, animate: isActive && state.isPlaying),
                                title: Text(
                                  s.name,
                                  style: TextStyle(
                                    fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                                    color: isActive ? const Color(0xFF38BDF8) : null,
                                  ),
                                ),
                                subtitle: Text(s.artist ?? '', style: const TextStyle(fontSize: 12)),
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                                  onPressed: () => state.removeFromQueue(index),
                                ),
                                onTap: () => state.playQueue(state.queue, index: index),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

// ============================================================
// KÜTÜPHANE
// ============================================================
class LunaLibrary extends StatelessWidget {
  const LunaLibrary({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Şarkılar', icon: Icon(Icons.music_note)),
              Tab(text: 'Sanatçılar', icon: Icon(Icons.person)),
              Tab(text: 'Albümler', icon: Icon(Icons.album)),
              Tab(text: 'Türler', icon: Icon(Icons.category)),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            LunaSongsList(),
            LunaArtistsList(),
            LunaAlbumsList(),
            LunaGenresList(),
          ],
        ),
      ),
    );
  }
}

class LunaSongsList extends StatelessWidget {
  const LunaSongsList({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<LunaState>(
      builder: (context, state, child) {
        if (state.library.isEmpty) {
          return const Center(child: Text('Kütüphanede şarkı yok', style: TextStyle(color: Colors.grey)));
        }
        return ListView.builder(
          itemCount: state.library.length,
          itemBuilder: (context, index) {
            final s = state.library[index];
            final isCurrent = state.currentSong?.id == s.id && state.currentSong?.path == s.path;
            return ListTile(
              leading: lunaAlbumArt(s, size: 42, animate: isCurrent && state.isPlaying),
              title: Text(s.name),
              subtitle: Text('${s.artist ?? 'Bilinmeyen'} - ${s.album ?? 'Albüm Yok'}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(
                      s.isFavorite ? Icons.favorite : Icons.favorite_border,
                      color: s.isFavorite ? Colors.red : null,
                    ),
                    onPressed: () => state.toggleFavoriteSong(s.id!, !s.isFavorite),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add_circle, color: Color(0xFF38BDF8)),
                    onPressed: () => state.addToQueue(s),
                  ),
                ],
              ),
              onTap: () => state.playQueue(state.library, index: index),
            );
          },
        );
      },
    );
  }
}

class LunaArtistsList extends StatelessWidget {
  const LunaArtistsList({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<LunaState>(
      builder: (context, state, child) {
        final artists = <String>{};
        for (final s in state.library) {
          if (s.artist != null) artists.add(s.artist!);
        }
        final list = artists.toList()..sort();
        return ListView.builder(
          itemCount: list.length,
          itemBuilder: (context, index) => ListTile(
            leading: const Icon(Icons.person, color: Color(0xFF38BDF8)),
            title: Text(list[index]),
            onTap: () {
              final filtered = state.library.where((s) => s.artist == list[index]).toList();
              state.playQueue(filtered, index: 0);
            },
          ),
        );
      },
    );
  }
}

class LunaAlbumsList extends StatelessWidget {
  const LunaAlbumsList({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<LunaState>(
      builder: (context, state, child) {
        final albums = <String>{};
        for (final s in state.library) {
          if (s.album != null) albums.add(s.album!);
        }
        final list = albums.toList()..sort();
        return ListView.builder(
          itemCount: list.length,
          itemBuilder: (context, index) => ListTile(
            leading: const Icon(Icons.album, color: Color(0xFF38BDF8)),
            title: Text(list[index]),
            onTap: () {
              final filtered = state.library.where((s) => s.album == list[index]).toList();
              state.playQueue(filtered, index: 0);
            },
          ),
        );
      },
    );
  }
}

class LunaGenresList extends StatelessWidget {
  const LunaGenresList({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<LunaState>(
      builder: (context, state, child) {
        final genres = <String>{};
        for (final s in state.library) {
          if (s.genre != null) genres.add(s.genre!);
        }
        final list = genres.toList()..sort();
        return ListView.builder(
          itemCount: list.length,
          itemBuilder: (context, index) => ListTile(
            leading: const Icon(Icons.category, color: Color(0xFF38BDF8)),
            title: Text(list[index]),
            onTap: () {
              final filtered = state.library.where((s) => s.genre == list[index]).toList();
              state.playQueue(filtered, index: 0);
            },
          ),
        );
      },
    );
  }
}

// ============================================================
// ÇALMA LISTELERİ
// ============================================================
class LunaPlaylists extends StatelessWidget {
  const LunaPlaylists({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<LunaState>(
      builder: (context, state, child) {
        return Scaffold(
          body: FutureBuilder<List<Playlist>>(
            future: state.getPlaylists(),
            builder: (context, snapshot) {
              if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
              final playlists = snapshot.data!;
              if (playlists.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.list, size: 64, color: Colors.grey),
                      const SizedBox(height: 16),
                      const Text('Henüz çalma listesi yok', style: TextStyle(color: Colors.grey)),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: () => _createPlaylistDialog(context, state),
                        icon: const Icon(Icons.add),
                        label: const Text('Yeni Oluştur'),
                      ),
                    ],
                  ),
                );
              }
              return ListView.builder(
                itemCount: playlists.length,
                itemBuilder: (context, index) {
                  final p = playlists[index];
                  return ListTile(
                    title: Text(p.name),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete, color: Colors.redAccent),
                      onPressed: () => state.deletePlaylist(p.id!),
                    ),
                    onTap: () => _viewPlaylist(context, state, p.id!, p.name),
                  );
                },
              );
            },
          ),
          floatingActionButton: FloatingActionButton(
            onPressed: () => _createPlaylistDialog(context, state),
            child: const Icon(Icons.add),
          ),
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
        content: TextField(controller: c, decoration: const InputDecoration(hintText: 'İsim')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          ElevatedButton(
            onPressed: () async {
              if (c.text.isNotEmpty) {
                await state.createPlaylist(c.text);
                Navigator.pop(ctx);
              }
            },
            child: const Text('Oluştur'),
          ),
        ],
      ),
    );
  }

  static void _viewPlaylist(BuildContext context, LunaState state, int playlistId, String name) async {
    final songs = await state.getPlaylistSongs(playlistId);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (_, controller) => Container(
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
            ),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.grey[700], borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Text(name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    const Spacer(),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
              ),
              const Divider(),
              Expanded(
                child: songs.isEmpty
                    ? const Center(child: Text('Boş', style: TextStyle(color: Colors.grey)))
                    : ListView.builder(
                        controller: controller,
                        itemCount: songs.length,
                        itemBuilder: (_, i) {
                          final s = songs[i];
                          return ListTile(
                            leading: lunaAlbumArt(s, size: 42),
                            title: Text(s.name),
                            onTap: () {
                              state.playQueue(songs, index: i);
                              Navigator.pop(ctx);
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// FAVORİLER
// ============================================================
class LunaFavorites extends StatelessWidget {
  const LunaFavorites({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<LunaState>(
      builder: (context, state, child) {
        return FutureBuilder<List<Song>>(
          future: state.getFavorites(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
            final favs = snapshot.data!;
            if (favs.isEmpty) {
              return const Center(child: Text('Henüz beğenilen şarkı yok', style: TextStyle(color: Colors.grey)));
            }
            return ListView.builder(
              itemCount: favs.length,
              itemBuilder: (context, index) {
                final s = favs[index];
                return ListTile(
                  leading: lunaAlbumArt(s, size: 42),
                  title: Text(s.name),
                  subtitle: Text(s.artist ?? 'Bilinmeyen Sanatçı'),
                  trailing: IconButton(
                    icon: const Icon(Icons.play_circle, color: Color(0xFF38BDF8)),
                    onPressed: () => state.playQueue(favs, index: index),
                  ),
                );
              },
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
class LunaSettings extends StatelessWidget {
  const LunaSettings({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<LunaState>(
      builder: (context, state, child) {
        return ListView(
          children: [
            SwitchListTile(
              title: const Text('Açılışta Otomatik Şarkı Oynat'),
              subtitle: const Text('Kütüphanedeki şarkıyı otomatik başlatır'),
              value: state.autoPlayOnLaunch,
              onChanged: state.setAutoPlayOnLaunch,
            ),
            const Divider(),
            ListTile(
              title: const Text('Karanlık Tema'),
              trailing: Switch(
                value: state.themeMode == ThemeMode.dark,
                onChanged: (v) => state.setTheme(v ? ThemeMode.dark : ThemeMode.light),
              ),
            ),
            const Divider(),
            ListTile(
              title: const Text('Ekolayzer (Bass / Orta / Treble)'),
              subtitle: const Text('Ses ayarlarını simüle eder'),
              trailing: const Icon(Icons.equalizer, color: Color(0xFF38BDF8)),
              onTap: () => _equalizerDialog(context),
            ),
            const Divider(),
            ListTile(
              title: const Text('Oynatma Hızı'),
              subtitle: Text('${state.speed.toStringAsFixed(1)}x'),
              trailing: const Icon(Icons.speed, color: Color(0xFF38BDF8)),
              onTap: () => _speedDialog(context, state),
            ),
            const Divider(),
            ListTile(
              title: const Text('Uyku Zamanlayıcısı'),
              subtitle: const Text('Belirli süre sonra müziği durdurur'),
              trailing: const Icon(Icons.timer, color: Colors.orange),
              onTap: () => _sleepTimerDialog(context, state),
            ),
            const Divider(),
            ListTile(
              title: const Text('Şarkı Sözleri'),
              subtitle: const Text('Görüntüle / Düzenle'),
              trailing: const Icon(Icons.library_books, color: Color(0xFF38BDF8)),
              onTap: () => _lyricsDialog(context, state),
            ),
            const Divider(),
            ListTile(
              title: const Text('Hakkında'),
              subtitle: const Text('Luna : music player v1.2.0'),
              onTap: () => showAboutDialog(
                context: context,
                applicationName: 'Luna : music player',
                applicationVersion: '1.2.0',
                children: const [
                  Text('Lark Player tarzı animasyonlu, duraklat/durdur ayrı ve otomatik oynatmalı müzik çalar.'),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  static void _equalizerDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ekolayzer'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _eqSlider('Bass'),
            _eqSlider('Orta'),
            _eqSlider('Treble'),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Kapat'))],
      ),
    );
  }

  static Widget _eqSlider(String label) {
    return Slider(
      value: 0.5,
      min: 0,
      max: 1,
      divisions: 10,
      label: label,
      onChanged: (_) {},
    );
  }

  static void _speedDialog(BuildContext context, LunaState state) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Oynatma Hızı'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Slider(
              value: state.speed,
              min: 0.5,
              max: 2.0,
              divisions: 30,
              label: '${state.speed.toStringAsFixed(1)}x',
              onChanged: state.setSpeed,
            ),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tamam'))],
      ),
    );
  }

  static void _sleepTimerDialog(BuildContext context, LunaState state) {
    int minutes = 10;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Uyku Zamanlayıcısı'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Kaç dakika sonra durdurulsun?'),
            Slider(
              value: minutes.toDouble(),
              min: 5,
              max: 120,
              divisions: 23,
              label: '$minutes dakika',
              onChanged: (v) => minutes = v.toInt(),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          ElevatedButton(
            onPressed: () {
              state.startSleepTimer(minutes);
              Navigator.pop(ctx);
            },
            child: const Text('Başlat'),
          ),
        ],
      ),
    );
  }

  static void _lyricsDialog(BuildContext context, LunaState state) {
    final song = state.currentSong;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(song != null ? '${song.name} - Sözler' : 'Şarkı Sözleri'),
        content: const Text('Bu sürümde söz veritabanı yok. Şarkı sözleri eklenebilir.'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tamam'))],
      ),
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
    final results = state.library.where((s) =>
        s.name.toLowerCase().contains(q) ||
        (s.artist ?? '').toLowerCase().contains(q) ||
        (s.album ?? '').toLowerCase().contains(q)).toList();
    return ListView.builder(
      itemCount: results.length,
      itemBuilder: (context, index) {
        final s = results[index];
        return ListTile(
          leading: lunaAlbumArt(s, size: 42),
          title: Text(s.name),
          subtitle: Text(s.artist ?? 'Bilinmeyen Sanatçı'),
          onTap: () => state.playQueue(results, index: index),
        );
      },
    );
  }

  @override
  Widget buildSuggestions(BuildContext context) => const Center(child: Text('Arama yapın'));
}
