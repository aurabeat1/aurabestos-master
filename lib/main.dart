import 'dart:async';
import 'package:flutter/material.dart';

void main() {
  runApp(const AuraBeatApp());
}

class SongItem {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String duration;
  final int durationSec;
  final String coverUrl;
  final List<String> lyrics;

  const SongItem({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.durationSec,
    required this.coverUrl,
    required this.lyrics,
  });
}

class AuraBeatApp extends StatelessWidget {
  const AuraBeatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Aura Beat',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0D0E15),
        primaryColor: const Color(0xFF8A2BE2),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF9D4EDD),
          secondary: Color(0xFFFF2A6D),
          surface: Color(0xFF161824),
        ),
        fontFamily: 'Segoe UI',
        useMaterial3: true,
      ),
      home: const AuraBeatHomePage(),
    );
  }
}

class AuraBeatHomePage extends StatefulWidget {
  const AuraBeatHomePage({super.key});

  @override
  State<AuraBeatHomePage> createState() => _AuraBeatHomePageState();
}

class _AuraBeatHomePageState extends State<AuraBeatHomePage> {
  int _selectedTab = 0;
  bool _isPlaying = false;
  double _currentPosition = 18.0;
  double _volume = 0.85;
  bool _isLiked = false;
  bool _showLyrics = false;
  Timer? _playbackTimer;

  final List<SongItem> _songs = [
    const SongItem(
      id: '1',
      title: 'Midnight City',
      artist: 'M83',
      album: 'Hurry Up, We\'re Dreaming',
      duration: '4:03',
      durationSec: 243,
      coverUrl: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=300&q=80',
      lyrics: [
        'Waiting in a car',
        'Waiting for a ride in the dark',
        'The night city grows',
        'Look and see her eyes, they glow',
        'Waiting in a car',
        'Waiting for a ride in the dark',
        'The city is my church',
        'It wraps me in the blinding twilight',
      ],
    ),
    const SongItem(
      id: '2',
      title: 'Starboy',
      artist: 'The Weeknd ft. Daft Punk',
      album: 'Starboy',
      duration: '3:50',
      durationSec: 230,
      coverUrl: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=300&q=80',
      lyrics: [
        'I\'m tryna put you in the worst mood, ah',
        'P1 cleaner than your church shoes, ah',
        'Milli point two just to hurt you, ah',
        'All red Lamb\' just to tease you, ah',
        'Look what you\'ve done',
        'I\'m a motherfuckin\' starboy',
      ],
    ),
    const SongItem(
      id: '3',
      title: 'Get Lucky',
      artist: 'Daft Punk ft. Pharrell Williams',
      album: 'Random Access Memories',
      duration: '4:08',
      durationSec: 248,
      coverUrl: 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=300&q=80',
      lyrics: [
        'Like the legend of the phoenix',
        'All ends with beginnings',
        'What keeps the planet spinning',
        'The force from the beginning',
        'We\'ve come too far to give up who we are',
        'So let\'s raise the bar and our cups to the stars',
        'She\'s up all night \'til the sun',
        'I\'m up all night to get some',
        'She\'s up all night for good fun',
        'I\'m up all night to get lucky',
      ],
    ),
    const SongItem(
      id: '4',
      title: 'Blinding Lights',
      artist: 'The Weeknd',
      album: 'After Hours',
      duration: '3:20',
      durationSec: 200,
      coverUrl: 'https://images.unsplash.com/photo-1492684223066-81342ee5ff30?w=300&q=80',
      lyrics: [
        'Yeah',
        'I\'ve been tryna call',
        'I\'ve been on my own for long enough',
        'Maybe you can show me how to love, maybe',
        'I\'m going through withdrawals',
        'You don\'t even have to do too much',
        'You can turn me on with just a touch, baby',
        'I look around and Sin City\'s cold and empty',
      ],
    ),
    const SongItem(
      id: '5',
      title: 'Instant Crush',
      artist: 'Daft Punk ft. Julian Casablancas',
      album: 'Random Access Memories',
      duration: '5:37',
      durationSec: 337,
      coverUrl: 'https://images.unsplash.com/photo-1445985543470-41fdd5c31447?w=300&q=80',
      lyrics: [
        'I didn\'t want to be the one to forget',
        'I thought of everything I\'d never regret',
        'A little time with you is all that I get',
        'That\'s all we need because it\'s all we can take',
      ],
    ),
  ];

  late SongItem _currentSong;

  @override
  void initState() {
    super.initState();
    _currentSong = _songs.first;
  }

  void _togglePlayPause() {
    setState(() {
      _isPlaying = !_isPlaying;
    });

    if (_isPlaying) {
      _playbackTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_currentPosition < _currentSong.durationSec) {
          setState(() {
            _currentPosition += 1.0;
          });
        } else {
          _skipNext();
        }
      });
    } else {
      _playbackTimer?.cancel();
    }
  }

  void _skipNext() {
    final currentIndex = _songs.indexOf(_currentSong);
    final nextIndex = (currentIndex + 1) % _songs.length;
    setState(() {
      _currentSong = _songs[nextIndex];
      _currentPosition = 0;
    });
  }

  void _skipPrev() {
    final currentIndex = _songs.indexOf(_currentSong);
    final prevIndex = (currentIndex - 1 + _songs.length) % _songs.length;
    setState(() {
      _currentSong = _songs[prevIndex];
      _currentPosition = 0;
    });
  }

  void _selectSong(SongItem song) {
    setState(() {
      _currentSong = song;
      _currentPosition = 0;
      _isPlaying = true;
    });
    _playbackTimer?.cancel();
    _playbackTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_currentPosition < _currentSong.durationSec) {
        setState(() {
          _currentPosition += 1.0;
        });
      } else {
        _skipNext();
      }
    });
  }

  String _formatTime(double seconds) {
    int m = (seconds / 60).floor();
    int s = (seconds % 60).floor();
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _playbackTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          // Left Sidebar Navigation
          NavigationRail(
            backgroundColor: const Color(0xFF11131D),
            selectedIndex: _selectedTab,
            onDestinationSelected: (val) => setState(() => _selectedTab = val),
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 24.0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF8A2BE2), Color(0xFFFF2A6D)],
                      ),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF8A2BE2).withOpacity(0.5),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        )
                      ],
                    ),
                    child: const Icon(Icons.graphic_eq, color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 12),
                  const Text(
                    'Aura Beat',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            labelType: NavigationRailLabelType.all,
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home, color: Color(0xFFFF2A6D)),
                label: Text('Home'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.explore_outlined),
                selectedIcon: Icon(Icons.explore, color: Color(0xFFFF2A6D)),
                label: Text('Explore'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.queue_music_outlined),
                selectedIcon: Icon(Icons.queue_music, color: Color(0xFFFF2A6D)),
                label: Text('Library'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.auto_awesome_outlined),
                selectedIcon: Icon(Icons.auto_awesome, color: Color(0xFFFF2A6D)),
                label: Text('Automix DJ'),
              ),
            ],
          ),

          // Main Screen
          Expanded(
            child: Column(
              children: [
                // Top Search Bar
                _buildTopBar(),

                // Scrollable Content
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildHeroBanner(),
                        const SizedBox(height: 32),
                        _buildSectionHeader('Quick Picks & Recent', 'Listen again'),
                        const SizedBox(height: 16),
                        _buildTrackList(),
                        const SizedBox(height: 32),
                        _buildSectionHeader('Explore Moods & Genres', 'Curated for you'),
                        const SizedBox(height: 16),
                        _buildGenreGrid(),
                        const SizedBox(height: 40),
                      ],
                    ),
                  ),
                ),

                // Now Playing Bottom Player Bar
                _buildBottomPlayerDock(),
              ],
            ),
          ),

          // Right Lyrics Panel (Collapsible)
          if (_showLyrics) _buildLyricsSidePanel(),
        ],
      ),
    );
  }

  Widget _buildTopBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF11131D),
        border: Border(bottom: BorderSide(color: Colors.white.withOpacity(0.06))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                color: const Color(0xFF1A1C29),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Colors.white.withOpacity(0.08)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Icon(Icons.search, color: Colors.white.withOpacity(0.5)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: 'Search songs, albums, artists, or YouTube Music URLs...',
                        hintStyle: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 14),
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 24),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF8A2BE2).withOpacity(0.2),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF8A2BE2).withOpacity(0.5)),
            ),
            child: const Row(
              children: [
                Icon(Icons.bolt, color: Color(0xFFFF2A6D), size: 16),
                SizedBox(width: 6),
                Text(
                  'Lossless 24-bit/96kHz',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          const CircleAvatar(
            radius: 18,
            backgroundColor: Color(0xFF9D4EDD),
            child: Text('A', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroBanner() {
    return Container(
      width: double.infinity,
      height: 200,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          colors: [Color(0xFF3A0CA3), Color(0xFF7209B7), Color(0xFFF72585)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7209B7).withOpacity(0.4),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.all(28),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.3),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'AI AUTOMIX & SYNCED LYRICS',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.2, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Next-Gen Audio Experience',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: Colors.white),
                ),
                const SizedBox(height: 6),
                Text(
                  'Stream YouTube Music catalogue with zero ads, smart beat transitions, and dynamic mesh gradients.',
                  style: TextStyle(fontSize: 13, color: Colors.white.withOpacity(0.85)),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: () => _selectSong(_songs.first),
                  icon: const Icon(Icons.play_arrow, color: Colors.black),
                  label: const Text('Play Featured Mix', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 20),
          Container(
            width: 140,
            height: 140,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(color: Colors.black.withOpacity(0.4), blurRadius: 16, offset: const Offset(0, 4)),
              ],
              image: DecorationImage(
                image: NetworkImage(_currentSong.coverUrl),
                fit: BoxFit.cover,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, String subtitle) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
            Text(subtitle, style: TextStyle(fontSize: 13, color: Colors.white.withOpacity(0.5))),
          ],
        ),
        TextButton(
          onPressed: () {},
          child: const Text('See all', style: TextStyle(color: Color(0xFFFF2A6D))),
        ),
      ],
    );
  }

  Widget _buildTrackList() {
    return Column(
      children: _songs.map((song) {
        final isSelected = song.id == _currentSong.id;
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF8A2BE2).withOpacity(0.15) : const Color(0xFF141724),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? const Color(0xFF8A2BE2).withOpacity(0.4) : Colors.transparent,
            ),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                song.coverUrl,
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Container(
                  width: 48,
                  height: 48,
                  color: const Color(0xFF232738),
                  child: const Icon(Icons.music_note, color: Colors.white54),
                ),
              ),
            ),
            title: Text(
              song.title,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: isSelected ? const Color(0xFFFF2A6D) : Colors.white,
              ),
            ),
            subtitle: Text(
              '${song.artist} • ${song.album}',
              style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 13),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(song.duration, style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 13)),
                const SizedBox(width: 16),
                IconButton(
                  icon: Icon(
                    isSelected && _isPlaying ? Icons.pause_circle_filled : Icons.play_circle_filled,
                    color: isSelected ? const Color(0xFFFF2A6D) : Colors.white70,
                    size: 32,
                  ),
                  onPressed: () {
                    if (isSelected) {
                      _togglePlayPause();
                    } else {
                      _selectSong(song);
                    }
                  },
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildGenreGrid() {
    final genres = [
      {'name': 'Chill & Lo-Fi', 'color': const [Color(0xFF2B5876), Color(0xFF4E4376)]},
      {'name': 'EDM & Dance', 'color': const [Color(0xFFFF0844), Color(0xFFFFB199)]},
      {'name': 'Hip-Hop & R&B', 'color': const [Color(0xFFF12711), Color(0xFFF5AF19)]},
      {'name': 'Synthwave / Retro', 'color': const [Color(0xFF8A2387), Color(0xFFE94057)]},
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: genres.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
        childAspectRatio: 1.6,
      ),
      itemBuilder: (context, index) {
        final g = genres[index];
        final colors = g['color'] as List<Color>;
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
            boxShadow: [
              BoxShadow(color: colors.first.withOpacity(0.3), blurRadius: 10, offset: const Offset(0, 4)),
            ],
          ),
          padding: const EdgeInsets.all(16),
          alignment: Alignment.bottomLeft,
          child: Text(
            g['name'] as String,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
          ),
        );
      },
    );
  }

  Widget _buildBottomPlayerDock() {
    return Container(
      height: 90,
      decoration: BoxDecoration(
        color: const Color(0xFF11131D),
        border: Border(top: BorderSide(color: Colors.white.withOpacity(0.08))),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        children: [
          // Current Track Info
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(
              _currentSong.coverUrl,
              width: 54,
              height: 54,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(width: 54, height: 54, color: const Color(0xFF232738)),
            ),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(_currentSong.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.white)),
              const SizedBox(height: 3),
              Text(_currentSong.artist, style: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.5))),
            ],
          ),
          IconButton(
            icon: Icon(_isLiked ? Icons.favorite : Icons.favorite_border, color: _isLiked ? Colors.redAccent : Colors.white60),
            onPressed: () => setState(() => _isLiked = !_isLiked),
          ),

          const Spacer(),

          // Central Controls & Scrubber
          Expanded(
            flex: 3,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.shuffle, size: 20, color: Colors.white60),
                      onPressed: () {},
                    ),
                    IconButton(
                      icon: const Icon(Icons.skip_previous, size: 26, color: Colors.white),
                      onPressed: _skipPrev,
                    ),
                    const SizedBox(width: 8),
                    Container(
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(colors: [Color(0xFF8A2BE2), Color(0xFFFF2A6D)]),
                      ),
                      child: IconButton(
                        icon: Icon(_isPlaying ? Icons.pause : Icons.play_arrow, size: 28, color: Colors.white),
                        onPressed: _togglePlayPause,
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.skip_next, size: 26, color: Colors.white),
                      onPressed: _skipNext,
                    ),
                    IconButton(
                      icon: const Icon(Icons.repeat, size: 20, color: Colors.white60),
                      onPressed: () {},
                    ),
                  ],
                ),
                Row(
                  children: [
                    Text(_formatTime(_currentPosition), style: TextStyle(fontSize: 11, color: Colors.white.withOpacity(0.5))),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                          trackHeight: 3,
                          activeTrackColor: const Color(0xFFFF2A6D),
                          inactiveTrackColor: Colors.white.withOpacity(0.15),
                          thumbColor: Colors.white,
                        ),
                        child: Slider(
                          value: _currentPosition.clamp(0.0, _currentSong.durationSec.toDouble()),
                          max: _currentSong.durationSec.toDouble(),
                          onChanged: (val) {
                            setState(() {
                              _currentPosition = val;
                            });
                          },
                        ),
                      ),
                    ),
                    Text(_currentSong.duration, style: TextStyle(fontSize: 11, color: Colors.white.withOpacity(0.5))),
                  ],
                ),
              ],
            ),
          ),

          const Spacer(),

          // Right Controls (Lyrics, Volume)
          IconButton(
            icon: Icon(Icons.lyrics, color: _showLyrics ? const Color(0xFFFF2A6D) : Colors.white60),
            tooltip: 'Synced Lyrics',
            onPressed: () => setState(() => _showLyrics = !_showLyrics),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.volume_up, size: 18, color: Colors.white60),
          SizedBox(
            width: 100,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
                trackHeight: 2,
                activeTrackColor: Colors.white70,
                inactiveTrackColor: Colors.white.withOpacity(0.15),
                thumbColor: Colors.white,
              ),
              child: Slider(
                value: _volume,
                onChanged: (v) => setState(() => _volume = v),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLyricsSidePanel() {
    return Container(
      width: 300,
      decoration: BoxDecoration(
        color: const Color(0xFF141724),
        border: Border(left: BorderSide(color: Colors.white.withOpacity(0.08))),
      ),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Synced Lyrics',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 20, color: Colors.white60),
                onPressed: () => setState(() => _showLyrics = false),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Provider: LRCLIB (Auto-synced)',
            style: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.5)),
          ),
          const Divider(height: 32, color: Colors.white10),
          Expanded(
            child: ListView.builder(
              itemCount: _currentSong.lyrics.length,
              itemBuilder: (context, idx) {
                final line = _currentSong.lyrics[idx];
                final isCurrentLine = idx == 2;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    line,
                    style: TextStyle(
                      fontSize: isCurrentLine ? 18 : 15,
                      fontWeight: isCurrentLine ? FontWeight.bold : FontWeight.normal,
                      color: isCurrentLine ? const Color(0xFFFF2A6D) : Colors.white.withOpacity(0.4),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
