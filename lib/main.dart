import 'dart:io';
import 'dart:async';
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
        orderBy: 'lastPlayed DESC', limit: 50);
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
// UYGULAMA DURUMU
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
  double _volume = 0.7;
  double _speed = 1.0;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Timer? _sleepTimer;
  int _sleepSecondsLeft = 0;
  ThemeMode _themeMode = ThemeMode.dark;

  List<Song> get library => _library;
  List<Song> get queue => _queue;
  int? get currentIndex => _currentIndex;
  Song? get currentSong =>
      _currentIndex != null && _currentIndex! < _queue.length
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

  LunaState() {
    _initPlayer();
    _loadLibrary();
    _loadSettings();
  }

  Future<void> _initPlayer() async {
    _player.onPlayerStateChanged.listen((state) {
      _isPlaying = state == PlayerState.playing;
      notifyListeners();
    });
    _player.onPositionChanged.listen((p) => _position = p);
    _player.onDurationChanged.listen((d) => _duration = d);
    _player.onPlayerComplete.listen((_) {
      if (_repeatMode == RepeatMode.one) {
        _player.seek(Duration.zero);
        _player.resume();
      } else {
        next();
      }
    });
    await _player.setVolume(_volume);
    await _player.setPlaybackRate(_speed);
  }

  Future<void> _loadLibrary() async {
    _library = await _db.getSongs();
    if (_queue.isEmpty && _library.isNotEmpty) _queue = List.of(_library);
    notifyListeners();
  }

  Future<void> _loadSettings() async {
    final theme = await _db.getSetting('theme');
    if (theme == 'light') _themeMode = ThemeMode.light;
    final vol = await _db.getSetting('volume');
    if (vol != null) _volume = double.tryParse(vol) ?? 0.7;
    await _player.setVolume(_volume);
    notifyListeners();
  }

  Future<void> playQueue(List<Song> queue, {int index = 0}) async {
    if (queue.isEmpty) return;
    _queue = queue;
    _currentIndex = index;
    await _playCurrent();
  }

  Future<void> _playCurrent() async {
    if (_currentIndex == null || _currentIndex! < 0 || _currentIndex! >= _queue.length) return;
    final song = _queue[_currentIndex!];
    await _player.stop();
    await _player.play(DeviceFileSource(song.path));
    await _player.setVolume(_volume);
    await _player.setPlaybackRate(_speed);
    _isPlaying = true;
    await _db.incrementPlayCount(song.id!, DateTime.now().toIso8601String());
    notifyListeners();
  }

  Future<void> togglePlayPause() async {
    if (currentSong == null) return;
    if (_isPlaying) {
      await _player.pause();
    } else {
      await _player.resume();
    }
    _isPlaying = !_isPlaying;
    notifyListeners();
  }

  Future<void> seek(Duration pos) async => await _player.seek(pos);

  Future<void> next() async {
    if (_queue.isEmpty) return;
    int nextIdx;
    if (_isShuffle) {
      nextIdx = DateTime.now().millisecond % _queue.length;
      while (_queue.length > 1 && nextIdx == _currentIndex) {
        nextIdx = (nextIdx + 1) % _queue.length;
      }
    } else {
      nextIdx = (_currentIndex ?? -1) + 1;
      if (nextIdx >= _queue.length) {
        if (_repeatMode == RepeatMode.all) {
          nextIdx = 0;
        } else {
          return;
        }
      }
    }
    _currentIndex = nextIdx;
    await _playCurrent();
  }

  Future<void> previous() async {
    if (_currentIndex == null) return;
    if (_position.inSeconds > 3) {
      await _player.seek(Duration.zero);
    } else {
      int prev = _currentIndex! - 1;
      if (prev < 0) {
        if (_repeatMode == RepeatMode.all) {
          prev = _queue.length - 1;
        } else {
          return;
        }
      }
      _currentIndex = prev;
      await _playCurrent();
    }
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
    _volume = v.clamp(0, 1);
    _player.setVolume(_volume);
    _db.setSetting('volume', _volume.toString());
    notifyListeners();
  }

  void setSpeed(double v) {
    _speed = v.clamp(0.5, 2.0);
    _player.setPlaybackRate(_speed);
    notifyListeners();
  }

  void addToQueue(Song song, {int? index}) {
    if (index == null) {
      _queue.add(song);
    } else {
      _queue.insert(index.clamp(0, _queue.length), song);
    }
    notifyListeners();
  }

  void removeFromQueue(int index) {
    _queue.removeAt(index);
    if (_currentIndex == index) {
      _player.stop();
      _currentIndex = null;
    } else if (_currentIndex != null && _currentIndex! > index) {
      _currentIndex = _currentIndex! - 1;
    }
    notifyListeners();
  }

  void clearQueue() {
    _queue.clear();
    _currentIndex = null;
    _player.stop();
    notifyListeners();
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
        _player.pause();
        _isPlaying = false;
        notifyListeners();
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

  Future<void> addSongToLibrary(Song song) async {
    final id = await _db.insertSong(song);
    final map = song.toMap();
    map['id'] = id;
    _library.insert(0, Song.fromMap(map));
    notifyListeners();
  }

  Future<void> deleteLibrarySong(int id) async {
    await _db.deleteSong(id);
    _library.removeWhere((s) => s.id == id);
    _queue.removeWhere((s) => s.id == id);
    if (_currentIndex != null && _currentIndex! >= _queue.length) {
      _currentIndex = null;
      _player.stop();
    }
    notifyListeners();
  }

  Future<void> toggleFavoriteSong(int id, bool val) async {
    await _db.toggleFavorite(id, val);
    final idx = _library.indexWhere((s) => s.id == id);
    if (idx != -1) {
      _library[idx] = _library[idx].copyWith(isFavorite: val);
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
// YARDIMCI
// ============================================================
String formatDuration(Duration d) {
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
}

Widget lunaAlbumArt(Song? song, {double size = 120}) {
  if (song != null &&
      song.albumArtPath != null &&
      File(song.albumArtPath!).existsSync()) {
    return CircleAvatar(
      radius: size / 2,
      backgroundImage: FileImage(File(song.albumArtPath!)),
    );
  }
  return CircleAvatar(
    radius: size / 2,
    backgroundColor: const Color(0xFF38BDF8).withOpacity(0.2),
    child: Text(
      song?.name.isNotEmpty == true ? song!.name[0].toUpperCase() : 'L',
      style: TextStyle(
        color: const Color(0xFF38BDF8),
        fontSize: size / 3,
        fontWeight: FontWeight.bold,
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
              scaffoldBackgroundColor: const Color(0xFFF5F7FA),
              cardColor: Colors.white,
              colorScheme: const ColorScheme.light(primary: Color(0xFF38BDF8)),
            ),
            darkTheme: ThemeData.dark().copyWith(
              scaffoldBackgroundColor: const Color(0xFF0F172A),
              cardColor: const Color(0xFF1E293B),
              colorScheme: const ColorScheme.dark(primary: Color(0xFF38BDF8)),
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Luna : music player'),
        centerTitle: true,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () => showSearch(context: context, delegate: LunaSearchDelegate()),
          ),
        ],
      ),
      body: _pages[_selectedIndex],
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
      allowMultiple: false,
    );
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
              await state.addSongToLibrary(song);
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Şarkı kütüphaneye eklendi')),
              );
            },
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// OYNATICI
// ============================================================
class LunaNowPlaying extends StatelessWidget {
  const LunaNowPlaying({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<LunaState>(
      builder: (context, state, child) {
        final song = state.currentSong;
        return Column(
          children: [
            Expanded(
              flex: 2,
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
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          lunaAlbumArt(song, size: 140),
                          const SizedBox(height: 20),
                          Text(
                            song.name,
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Text(song.artist ?? 'Bilinmeyen Sanatçı', style: const TextStyle(color: Colors.grey)),
                          const SizedBox(height: 4),
                          Text(song.album ?? 'Albüm Bilinmiyor', style: const TextStyle(color: Colors.grey)),
                          const SizedBox(height: 16),
                          if (song.genre != null)
                            Chip(
                              label: Text(song.genre!),
                              backgroundColor: const Color(0xFF38BDF8).withOpacity(0.2),
                            ),
                        ],
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(formatDuration(state.position), style: const TextStyle(color: Colors.grey)),
                      Text(formatDuration(state.duration), style: const TextStyle(color: Colors.grey)),
                    ],
                  ),
                  Slider(
                    min: 0,
                    max: state.duration.inSeconds.toDouble().clamp(0, double.infinity),
                    value: state.position.inSeconds.toDouble().clamp(0, state.duration.inSeconds.toDouble()),
                    onChanged: (v) => state.seek(Duration(seconds: v.toInt())),
                    activeColor: const Color(0xFF38BDF8),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.skip_previous, size: 32),
                  onPressed: state.previous,
                ),
                const SizedBox(width: 16),
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF38BDF8),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF38BDF8).withOpacity(0.5),
                        blurRadius: 15,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: IconButton(
                    icon: Icon(
                      state.isPlaying ? Icons.pause : Icons.play_arrow,
                      color: const Color(0xFF0F172A),
                      size: 36,
                    ),
                    onPressed: state.togglePlayPause,
                  ),
                ),
                const SizedBox(width: 16),
                IconButton(
                  icon: const Icon(Icons.skip_next, size: 32),
                  onPressed: state.next,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: Icon(
                    state.isShuffle ? Icons.shuffle : Icons.shuffle_outlined,
                    color: state.isShuffle ? const Color(0xFF38BDF8) : Colors.grey,
                  ),
                  onPressed: state.toggleShuffle,
                ),
                const SizedBox(width: 24),
                IconButton(
                  icon: Icon(
                    state.repeatMode == RepeatMode.none
                        ? Icons.repeat
                        : state.repeatMode == RepeatMode.one
                            ? Icons.repeat_one
                            : Icons.repeat,
                    color: state.repeatMode != RepeatMode.none ? const Color(0xFF38BDF8) : Colors.grey,
                  ),
                  onPressed: state.cycleRepeat,
                ),
              ],
            ),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Row(
                children: [
                  const Icon(Icons.volume_up, color: Colors.grey),
                  Expanded(
                    child: Slider(
                      value: state.volume,
                      min: 0,
                      max: 1,
                      divisions: 10,
                      activeColor: const Color(0xFF38BDF8),
                      onChanged: state.setVolume,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (state.sleepSecondsLeft > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 40),
                child: Row(
                  children: [
                    const Icon(Icons.timer, color: Colors.orange),
                    const SizedBox(width: 8),
                    Text('Uyku zamanlayıcısı: ${state.sleepSecondsLeft} sn',
                        style: const TextStyle(color: Colors.orange)),
                    const Spacer(),
                    TextButton(onPressed: state.cancelSleepTimer, child: const Text('İptal')),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            Expanded(
              flex: 3,
              child: state.queue.isEmpty
                  ? const Center(child: Text('Sıra boş', style: TextStyle(color: Colors.grey)))
                  : ListView.builder(
                      itemCount: state.queue.length,
                      itemBuilder: (context, index) {
                        final s = state.queue[index];
                        final isActive = index == state.currentIndex;
                        return ListTile(
                          leading: lunaAlbumArt(s, size: 40),
                          title: Text(
                            s.name,
                            style: TextStyle(color: isActive ? Colors.white : Colors.grey[300]),
                          ),
                          subtitle: Text(
                            s.artist ?? '',
                            style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                                onPressed: () => state.removeFromQueue(index),
                              ),
                            ],
                          ),
                          onTap: () => state.playQueue(state.queue, index: index),
                          selected: isActive,
                          selectedTileColor: const Color(0xFF38BDF8).withOpacity(0.2),
                        );
                      },
                    ),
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
            return ListTile(
              leading: lunaAlbumArt(s, size: 40),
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
                            leading: lunaAlbumArt(s, size: 40),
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
                  leading: lunaAlbumArt(s, size: 40),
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
              subtitle: const Text('Luna : music player v1.0.0'),
              onTap: () => showAboutDialog(
                context: context,
                applicationName: 'Luna : music player',
                applicationVersion: '1.0.0',
                children: const [
                  Text('Eksiksiz kapsamlı mobil müzik çalar.'),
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
          leading: lunaAlbumArt(s, size: 40),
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
