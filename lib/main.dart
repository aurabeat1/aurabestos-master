import 'dart:async';
import 'package:flutter/material.dart';
import 'audio_bridge.dart';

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

class AuraBeatApp extends StatefulWidget {
  const AuraBeatApp({super.key});

  @override
  State<AuraBeatApp> createState() => _AuraBeatAppState();
}

class _AuraBeatAppState extends State<AuraBeatApp> {
  bool _isDarkEspresso = false;

  void _toggleTheme() {
    setState(() {
      _isDarkEspresso = !_isDarkEspresso;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Theme colors derived from the aesthetic peach/cream image
    const creamBg = Color(0xFFFEDBB3);
    const darkEspressoBg = Color(0xFF1A1614);

    return MaterialApp(
      title: 'Aura Beat',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: _isDarkEspresso ? Brightness.dark : Brightness.light,
        scaffoldBackgroundColor: _isDarkEspresso ? darkEspressoBg : creamBg,
        primaryColor: Colors.black,
        colorScheme: _isDarkEspresso
            ? const ColorScheme.dark(
                primary: Color(0xFFFEDBB3),
                secondary: Color(0xFFF9CAA0),
                surface: Color(0xFF26201D),
              )
            : const ColorScheme.light(
                primary: Colors.black,
                secondary: Color(0xFF2D2520),
                surface: Color(0xFFFFF2E3),
              ),
        fontFamily: 'Segoe UI',
        useMaterial3: true,
      ),
      home: AuraBeatHomePage(
        isDarkEspresso: _isDarkEspresso,
        onToggleTheme: _toggleTheme,
      ),
    );
  }
}

/// Custom painted black circular emblem with peach/cream soundwave arcs
class AuraLogo extends StatelessWidget {
  final double size;
  final Color circleColor;
  final Color waveColor;

  const AuraLogo({
    super.key,
    this.size = 54,
    this.circleColor = Colors.black,
    this.waveColor = const Color(0xFFFEDBB3),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: circleColor,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.18),
            blurRadius: size * 0.16,
            offset: Offset(0, size * 0.06),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _AuraSoundwavePainter(waveColor),
      ),
    );
  }
}

class _AuraSoundwavePainter extends CustomPainter {
  final Color waveColor;
  _AuraSoundwavePainter(this.waveColor);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = waveColor
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final cx = size.width * 0.50;
    final cy = size.height * 0.54;

    // Top arc (longest, thickest)
    paint.strokeWidth = size.width * 0.088;
    final r1 = size.width * 0.31;
    final rect1 = Rect.fromCircle(center: Offset(cx, cy + r1 * 0.62), radius: r1);
    canvas.drawArc(rect1, -2.40, 1.44, false, paint);

    // Middle arc
    paint.strokeWidth = size.width * 0.080;
    final r2 = size.width * 0.22;
    final rect2 = Rect.fromCircle(center: Offset(cx, cy + r2 * 0.58), radius: r2);
    canvas.drawArc(rect2, -2.45, 1.40, false, paint);

    // Bottom arc (shortest)
    paint.strokeWidth = size.width * 0.072;
    final r3 = size.width * 0.145;
    final rect3 = Rect.fromCircle(center: Offset(cx, cy + r3 * 0.52), radius: r3);
    canvas.drawArc(rect3, -2.52, 1.35, false, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class AuraBeatHomePage extends StatefulWidget {
  final bool isDarkEspresso;
  final VoidCallback onToggleTheme;

  const AuraBeatHomePage({
    super.key,
    required this.isDarkEspresso,
    required this.onToggleTheme,
  });

  @override
  State<AuraBeatHomePage> createState() => _AuraBeatHomePageState();
}

class _AuraBeatHomePageState extends State<AuraBeatHomePage> {
  int _selectedNav = 0;
  bool _isPlaying = false;
  double _currentPosition = 24.0;
  double _volume = 0.85;
  bool _isLiked = false;
  bool _showLyrics = false;
  Timer? _playbackTimer;

  // Spatial Audio State
  bool _isSpatialAudio = false;
  String _spatialPreset = 'Natural';
  double _spatialWidth = 1.3;
  double _spatialDepth = 0.25;
  double _spatialIntensity = 0.75;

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
      WebAudioBridge.play(_currentSong.title);
      WebAudioBridge.setSpatial(_isSpatialAudio, _spatialWidth, _spatialDepth, _spatialIntensity);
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
      WebAudioBridge.pause();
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
    if (_isPlaying) {
      WebAudioBridge.play(_currentSong.title);
      WebAudioBridge.setSpatial(_isSpatialAudio, _spatialWidth, _spatialDepth, _spatialIntensity);
    }
  }

  void _skipPrev() {
    final currentIndex = _songs.indexOf(_currentSong);
    final prevIndex = (currentIndex - 1 + _songs.length) % _songs.length;
    setState(() {
      _currentSong = _songs[prevIndex];
      _currentPosition = 0;
    });
    if (_isPlaying) {
      WebAudioBridge.play(_currentSong.title);
      WebAudioBridge.setSpatial(_isSpatialAudio, _spatialWidth, _spatialDepth, _spatialIntensity);
    }
  }

  void _selectSong(SongItem song) {
    setState(() {
      _currentSong = song;
      _currentPosition = 0;
      _isPlaying = true;
    });
    WebAudioBridge.play(song.title);
    WebAudioBridge.setSpatial(_isSpatialAudio, _spatialWidth, _spatialDepth, _spatialIntensity);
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
    final isDark = widget.isDarkEspresso;
    final cardBg = isDark ? const Color(0xFF26201D) : const Color(0xFFFFF4E6);
    final cardBorder = isDark ? Colors.white.withOpacity(0.08) : Colors.black.withOpacity(0.06);
    final textPrimary = isDark ? const Color(0xFFFEDBB3) : const Color(0xFF141210);
    final textMuted = isDark ? Colors.white.withOpacity(0.55) : const Color(0xFF756457);

    return Scaffold(
      body: Row(
        children: [
          // Left Aesthetic Navigation Rail
          _buildSidebar(isDark, textPrimary, textMuted),

          // Main Center Content
          Expanded(
            child: Column(
              children: [
                _buildHeader(isDark, cardBg, textPrimary, textMuted),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Aesthetic Hero Banner featuring the Emblem
                        _buildAestheticHero(isDark),
                        const SizedBox(height: 36),

                        // Section 1: Quick Picks
                        _buildSectionHeader('Curated Atmosphere', 'Recently loved & recommended', textPrimary, textMuted),
                        const SizedBox(height: 16),
                        _buildSongList(isDark, cardBg, cardBorder, textPrimary, textMuted),
                        const SizedBox(height: 36),

                        // Section 2: Aesthetic Moods & Vibe Collections
                        _buildSectionHeader('Aesthetic Vibes', 'Handcrafted frequencies', textPrimary, textMuted),
                        const SizedBox(height: 16),
                        _buildVibePills(isDark),
                        const SizedBox(height: 48),
                      ],
                    ),
                  ),
                ),

                // Floating Aesthetic Bottom Player Dock
                _buildBottomPlayer(isDark),
              ],
            ),
          ),

          // Right Synced Lyrics Sheet (Collapsible)
          if (_showLyrics) _buildLyricsDrawer(isDark, cardBg, textPrimary, textMuted),
        ],
      ),
    );
  }

  Widget _buildSidebar(bool isDark, Color textPrimary, Color textMuted) {
    return Container(
      width: 230,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161210) : const Color(0xFFF9D0A3),
        border: Border(
          right: BorderSide(color: isDark ? Colors.white10 : Colors.black.withOpacity(0.06)),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Logo & Branding
          Row(
            children: [
              const AuraLogo(
                size: 38,
                circleColor: Colors.black,
                waveColor: Color(0xFFFEDBB3),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Aura Beat',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                    color: textPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 36),

          // Nav Items
          _buildNavItem(0, Icons.home_rounded, 'Discover', isDark),
          _buildNavItem(1, Icons.auto_awesome, 'Aura Mix', isDark),
          _buildNavItem(2, Icons.favorite_rounded, 'Favorites', isDark),
          _buildNavItem(3, Icons.album_rounded, 'Library', isDark),

          const Spacer(),

          // Minimalist theme switcher pill
          InkWell(
            onTap: widget.onToggleTheme,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: isDark ? Colors.white10 : Colors.black.withOpacity(0.08),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  Icon(
                    isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                    size: 18,
                    color: textPrimary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isDark ? 'Beige Mode' : 'Espresso Dark',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label, bool isDark) {
    final isSelected = _selectedNav == index;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: InkWell(
        onTap: () => setState(() => _selectedNav = index),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? const Color(0xFFFEDBB3) : Colors.black)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: isSelected
                    ? (isDark ? Colors.black : const Color(0xFFFEDBB3))
                    : (isDark ? Colors.white60 : Colors.black54),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    color: isSelected
                        ? (isDark ? Colors.black : const Color(0xFFFEDBB3))
                        : (isDark ? Colors.white70 : Colors.black87),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(bool isDark, Color cardBg, Color textPrimary, Color textMuted) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1916) : const Color(0xFFFCD3A8),
        border: Border(bottom: BorderSide(color: isDark ? Colors.white10 : Colors.black.withOpacity(0.05))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF2A231F) : const Color(0xFFFFF2E2),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: isDark ? Colors.white12 : Colors.black.withOpacity(0.08)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  Icon(Icons.search, size: 20, color: textMuted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: 'Search songs, playlists, or YouTube Music audio...',
                        hintStyle: TextStyle(color: textMuted, fontSize: 13),
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF2E2622) : Colors.black,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                const Icon(Icons.graphic_eq, color: Color(0xFFFEDBB3), size: 16),
                const SizedBox(width: 8),
                Text(
                  'Lossless Stream',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isDark ? const Color(0xFFFEDBB3) : const Color(0xFFFEDBB3),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAestheticHero(bool isDark) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF241E1A) : const Color(0xFFFFF3E4),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: isDark ? Colors.white12 : Colors.black.withOpacity(0.08)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.35 : 0.08),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 32),
      child: Row(
        children: [
          // Central Hero Image matching the User's uploaded picture
          Container(
            width: 140,
            height: 140,
            decoration: BoxDecoration(
              color: const Color(0xFFFEDBB3),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.black.withOpacity(0.12)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.15),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: const Center(
              child: AuraLogo(
                size: 96,
                circleColor: Colors.black,
                waveColor: Color(0xFFFEDBB3),
              ),
            ),
          ),
          const SizedBox(width: 32),

          // Hero Text Content
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'BEIGE AESTHETIC EDITION',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.4,
                      color: Color(0xFFFEDBB3),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Pure Acoustic Harmony',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.6,
                    color: isDark ? const Color(0xFFFEDBB3) : const Color(0xFF141210),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Stream the complete YouTube Music catalog with ad-free lossless audio, AI beat transitions, and calm aesthetic simplicity.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: isDark ? Colors.white70 : const Color(0xFF6B584C),
                  ),
                ),
                const SizedBox(height: 18),
                ElevatedButton.icon(
                  onPressed: () => _selectSong(_songs.first),
                  icon: const Icon(Icons.play_arrow_rounded, color: Color(0xFFFEDBB3), size: 22),
                  label: const Text(
                    'Play Acoustic Flow',
                    style: TextStyle(color: Color(0xFFFEDBB3), fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, String subtitle, Color textPrimary, Color textMuted) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: textPrimary, letterSpacing: -0.3),
            ),
            Text(subtitle, style: TextStyle(fontSize: 13, color: textMuted)),
          ],
        ),
        TextButton(
          onPressed: () {},
          child: Text(
            'Explore All',
            style: TextStyle(color: textPrimary, fontWeight: FontWeight.bold, fontSize: 13),
          ),
        ),
      ],
    );
  }

  Widget _buildSongList(bool isDark, Color cardBg, Color cardBorder, Color textPrimary, Color textMuted) {
    return Column(
      children: _songs.map((song) {
        final isSelected = song.id == _currentSong.id;
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? const Color(0xFF332A24) : Colors.black.withOpacity(0.06))
                : cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? Colors.black : cardBorder,
              width: isSelected ? 1.5 : 1.0,
            ),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                song.coverUrl,
                width: 46,
                height: 46,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  width: 46,
                  height: 46,
                  color: isDark ? Colors.white10 : Colors.black12,
                  child: Icon(Icons.music_note, color: textPrimary),
                ),
              ),
            ),
            title: Text(
              song.title,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: textPrimary,
              ),
            ),
            subtitle: Text(
              '${song.artist} • ${song.album}',
              style: TextStyle(color: textMuted, fontSize: 12),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(song.duration, style: TextStyle(color: textMuted, fontSize: 13, fontWeight: FontWeight.w500)),
                const SizedBox(width: 14),
                IconButton(
                  icon: Icon(
                    isSelected && _isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                    color: Colors.black,
                    size: 34,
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

  Widget _buildVibePills(bool isDark) {
    final vibes = [
      {'title': 'Coffeehouse Acoustic', 'count': '42 tracks', 'icon': Icons.local_cafe_rounded},
      {'title': 'Minimal Sunset', 'count': '38 tracks', 'icon': Icons.wb_twilight_rounded},
      {'title': 'Nordic Ambient', 'count': '55 tracks', 'icon': Icons.cloud_queue_rounded},
      {'title': 'Pastel Lo-Fi Beats', 'count': '60 tracks', 'icon': Icons.headphones_rounded},
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: vibes.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
        childAspectRatio: 1.8,
      ),
      itemBuilder: (context, idx) {
        final v = vibes[idx];
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF28211D) : const Color(0xFFFFF4E6),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: isDark ? Colors.white12 : Colors.black.withOpacity(0.08)),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(v['icon'] as IconData, size: 22, color: Colors.black),
              const Spacer(),
              Text(
                v['title'] as String,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.black),
              ),
              Text(
                v['count'] as String,
                style: TextStyle(fontSize: 12, color: Colors.black.withOpacity(0.5)),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openSpatialAudioDialog(BuildContext context, bool isDark) {
    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final peach = const Color(0xFFFEDBB3);
            final dialogBg = isDark ? const Color(0xFF1E1A17) : const Color(0xFFFFF7ED);
            final fg = isDark ? Colors.white : Colors.black87;

            return Dialog(
              backgroundColor: dialogBg,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.black,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              _isSpatialAudio ? Icons.spatial_audio_rounded : Icons.spatial_audio_off_rounded,
                              color: peach,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Spatial Audio DSP',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: fg,
                                  ),
                                ),
                                Text(
                                  _isSpatialAudio ? 'Binaural Stereo Image Active' : 'Bypassed (Original Stereo)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: _isSpatialAudio ? const Color(0xFFD47A46) : Colors.grey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: _isSpatialAudio,
                            activeColor: Colors.black,
                            activeTrackColor: peach,
                            onChanged: (val) {
                              setState(() => _isSpatialAudio = val);
                              setDialogState(() => _isSpatialAudio = val);
                              WebAudioBridge.setSpatial(val, _spatialWidth, _spatialDepth, _spatialIntensity);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),

                      // Soundstage Visualizer Canvas
                      Container(
                        height: 120,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.black38 : const Color(0xFFF6E8D7),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: CustomPaint(
                          painter: _SoundstagePainter(
                            isEnabled: _isSpatialAudio,
                            intensity: _spatialIntensity,
                            width: _spatialWidth,
                            depth: _spatialDepth,
                            accentColor: isDark ? peach : Colors.black,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),

                      if (_isSpatialAudio) ...[
                        // Preset Selector
                        Text('Acoustic Presets', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: fg)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            _buildPresetChip('Natural', 1.8, 0.40, 0.90, setDialogState),
                            _buildPresetChip('Wide', 2.2, 0.55, 1.0, setDialogState),
                            _buildPresetChip('Concert', 2.5, 0.75, 1.0, setDialogState),
                            _buildPresetChip('Studio', 1.4, 0.20, 0.75, setDialogState),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Intensity Slider
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Spatial Intensity: ${(_spatialIntensity * 100).toInt()}%', style: TextStyle(fontSize: 12, color: fg)),
                            Text('Master DSP Mix', style: TextStyle(fontSize: 10, color: Colors.grey)),
                          ],
                        ),
                        Slider(
                          value: _spatialIntensity,
                          min: 0.0,
                          max: 1.0,
                          activeColor: isDark ? peach : Colors.black,
                          onChanged: (val) {
                            setState(() {
                              _spatialIntensity = val;
                              _spatialPreset = 'Custom';
                            });
                            setDialogState(() {
                              _spatialIntensity = val;
                              _spatialPreset = 'Custom';
                            });
                            WebAudioBridge.setSpatial(_isSpatialAudio, _spatialWidth, _spatialDepth, val);
                          },
                        ),

                        // Width Slider
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Soundstage Width: ${(_spatialWidth * 100).toInt()}%', style: TextStyle(fontSize: 12, color: fg)),
                            Text('Headroom Protected', style: TextStyle(fontSize: 10, color: Colors.grey)),
                          ],
                        ),
                        Slider(
                          value: _spatialWidth,
                          min: 1.0,
                          max: 2.5,
                          activeColor: isDark ? peach : Colors.black,
                          onChanged: (val) {
                            setState(() {
                              _spatialWidth = val;
                              _spatialPreset = 'Custom';
                            });
                            setDialogState(() {
                              _spatialWidth = val;
                              _spatialPreset = 'Custom';
                            });
                            WebAudioBridge.setSpatial(_isSpatialAudio, val, _spatialDepth, _spatialIntensity);
                          },
                        ),

                        // Depth Slider
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Acoustic Depth: ${(_spatialDepth * 100).toInt()}%', style: TextStyle(fontSize: 12, color: fg)),
                            Text('ITD Crossfeed', style: TextStyle(fontSize: 10, color: Colors.grey)),
                          ],
                        ),
                        Slider(
                          value: _spatialDepth,
                          min: 0.0,
                          max: 1.0,
                          activeColor: isDark ? peach : Colors.black,
                          onChanged: (val) {
                            setState(() {
                              _spatialDepth = val;
                              _spatialPreset = 'Custom';
                            });
                            setDialogState(() {
                              _spatialDepth = val;
                              _spatialPreset = 'Custom';
                            });
                            WebAudioBridge.setSpatial(_isSpatialAudio, _spatialWidth, val, _spatialIntensity);
                          },
                        ),
                      ],

                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (_isSpatialAudio)
                            TextButton(
                              onPressed: () {
                                setState(() {
                                  _spatialPreset = 'Natural';
                                  _spatialWidth = 1.3;
                                  _spatialDepth = 0.25;
                                  _spatialIntensity = 0.75;
                                });
                                setDialogState(() {
                                  _spatialPreset = 'Natural';
                                  _spatialWidth = 1.3;
                                  _spatialDepth = 0.25;
                                  _spatialIntensity = 0.75;
                                });
                              },
                              child: const Text('Reset', style: TextStyle(color: Colors.grey)),
                            ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.black,
                              foregroundColor: peach,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text('Done'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildPresetChip(String name, double width, double depth, double intensity, StateSetter setDialogState) {
    final isSelected = _spatialPreset == name;
    return ChoiceChip(
      label: Text(name),
      selected: isSelected,
      selectedColor: const Color(0xFFFEDBB3),
      labelStyle: TextStyle(
        fontSize: 11,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        color: isSelected ? Colors.black : Colors.grey,
      ),
      onSelected: (val) {
        if (val) {
          setState(() {
            _spatialPreset = name;
            _spatialWidth = width;
            _spatialDepth = depth;
            _spatialIntensity = intensity;
          });
          setDialogState(() {
            _spatialPreset = name;
            _spatialWidth = width;
            _spatialDepth = depth;
            _spatialIntensity = intensity;
          });
          WebAudioBridge.setSpatial(_isSpatialAudio, width, depth, intensity);
        }
      },
    );
  }

  Widget _buildBottomPlayer(bool isDark) {
    return Container(
      height: 104,
      decoration: BoxDecoration(
        color: Colors.black,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.25),
            blurRadius: 18,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Row(
        children: [
          // Track Info
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.network(
              _currentSong.coverUrl,
              width: 54,
              height: 54,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _currentSong.title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: Color(0xFFFEDBB3),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                _currentSong.artist,
                style: TextStyle(fontSize: 12, color: const Color(0xFFFEDBB3).withOpacity(0.65)),
              ),
            ],
          ),
          IconButton(
            icon: Icon(
              _isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              color: _isLiked ? const Color(0xFFFEDBB3) : Colors.white54,
              size: 20,
            ),
            onPressed: () => setState(() => _isLiked = !_isLiked),
          ),

          const Spacer(),

          // Center Controls & Scrubber
          Expanded(
            flex: 3,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.shuffle, size: 18, color: Colors.white54),
                      onPressed: () {},
                    ),
                    IconButton(
                      icon: const Icon(Icons.skip_previous_rounded, size: 24, color: Color(0xFFFEDBB3)),
                      onPressed: _skipPrev,
                    ),
                    const SizedBox(width: 8),
                    Container(
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xFFFEDBB3),
                      ),
                      child: IconButton(
                        icon: Icon(
                          _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          size: 26,
                          color: Colors.black,
                        ),
                        onPressed: _togglePlayPause,
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.skip_next_rounded, size: 24, color: Color(0xFFFEDBB3)),
                      onPressed: _skipNext,
                    ),
                    IconButton(
                      icon: const Icon(Icons.repeat, size: 18, color: Colors.white54),
                      onPressed: () {},
                    ),
                  ],
                ),
                Row(
                  children: [
                    Text(_formatTime(_currentPosition), style: TextStyle(fontSize: 11, color: const Color(0xFFFEDBB3).withOpacity(0.6))),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                          trackHeight: 3,
                          activeTrackColor: const Color(0xFFFEDBB3),
                          inactiveTrackColor: Colors.white.withOpacity(0.15),
                          thumbColor: const Color(0xFFFEDBB3),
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
                    Text(_currentSong.duration, style: TextStyle(fontSize: 11, color: const Color(0xFFFEDBB3).withOpacity(0.6))),
                  ],
                ),
              ],
            ),
          ),

          const Spacer(),

          // Right Controls (Spatial Audio, Lyrics, Volume)
          IconButton(
            icon: Icon(
              _isSpatialAudio ? Icons.spatial_audio_rounded : Icons.spatial_audio_off_rounded,
              color: _isSpatialAudio ? const Color(0xFFFEDBB3) : Colors.white54,
              size: 20,
            ),
            tooltip: _isSpatialAudio ? 'Spatial Audio: $_spatialPreset' : 'Spatial Audio (Off)',
            onPressed: () => _openSpatialAudioDialog(context, isDark),
          ),
          IconButton(
            icon: Icon(
              Icons.lyrics_rounded,
              color: _showLyrics ? const Color(0xFFFEDBB3) : Colors.white54,
              size: 20,
            ),
            tooltip: 'Synced Lyrics',
            onPressed: () => setState(() => _showLyrics = !_showLyrics),
          ),
          const SizedBox(width: 10),
          const Icon(Icons.volume_up_rounded, size: 18, color: Color(0xFFFEDBB3)),
          SizedBox(
            width: 90,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
                trackHeight: 2,
                activeTrackColor: const Color(0xFFFEDBB3),
                inactiveTrackColor: Colors.white.withOpacity(0.15),
                thumbColor: const Color(0xFFFEDBB3),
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

  Widget _buildLyricsDrawer(bool isDark, Color cardBg, Color textPrimary, Color textMuted) {
    return Container(
      width: 320,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1815) : const Color(0xFFFFF0DE),
        border: Border(left: BorderSide(color: isDark ? Colors.white12 : Colors.black.withOpacity(0.08))),
      ),
      padding: const EdgeInsets.all(26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Synced Lyrics',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textPrimary),
              ),
              IconButton(
                icon: Icon(Icons.close_rounded, size: 20, color: textMuted),
                onPressed: () => setState(() => _showLyrics = false),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Real-time lyric sync from LRCLIB',
            style: TextStyle(fontSize: 12, color: textMuted),
          ),
          Divider(height: 30, color: isDark ? Colors.white10 : Colors.black12),
          Expanded(
            child: ListView.builder(
              itemCount: _currentSong.lyrics.length,
              itemBuilder: (context, idx) {
                final line = _currentSong.lyrics[idx];
                final isCurrentLine = idx == 2;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Container(
                    padding: isCurrentLine ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8) : EdgeInsets.zero,
                    decoration: isCurrentLine
                        ? BoxDecoration(
                            color: Colors.black,
                            borderRadius: BorderRadius.circular(12),
                          )
                        : null,
                    child: Text(
                      line,
                      style: TextStyle(
                        fontSize: isCurrentLine ? 16 : 14,
                        fontWeight: isCurrentLine ? FontWeight.bold : FontWeight.w500,
                        color: isCurrentLine
                            ? const Color(0xFFFEDBB3)
                            : (isDark ? Colors.white54 : Colors.black54),
                      ),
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


class _SoundstagePainter extends CustomPainter {
  final bool isEnabled;
  final double intensity;
  final double width;
  final double depth;
  final Color accentColor;

  _SoundstagePainter({
    required this.isEnabled,
    required this.intensity,
    required this.width,
    required this.depth,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.72);

    // Ambient Depth Waves
    if (isEnabled) {
      for (int i = 1; i <= 3; i++) {
        final radius = (20.0 + i * 16.0) * (0.8 + depth * 0.4);
        final wavePaint = Paint()
          ..color = accentColor.withOpacity((0.15 + 0.2 * intensity) / i)
          ..strokeWidth = 1.5
          ..style = PaintingStyle.stroke;
        canvas.drawOval(
          Rect.fromCenter(center: center, width: radius * 2.2, height: radius * 1.3),
          wavePaint,
        );
      }
    }

    // Listener Head (Center)
    final headPaint = Paint()
      ..color = isEnabled ? accentColor : Colors.grey
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, 9, headPaint);

    // Left and Right Virtual Speakers
    final spread = 35.0 + (width - 1.0) * 55.0;
    final speakerY = center.dy - 35.0 - depth * 15.0;
    final leftSpeaker = Offset(center.dx - spread, speakerY);
    final rightSpeaker = Offset(center.dx + spread, speakerY);

    final speakerPaint = Paint()
      ..color = isEnabled ? accentColor : Colors.grey.withOpacity(0.5)
      ..style = PaintingStyle.fill;

    canvas.drawCircle(leftSpeaker, 7, speakerPaint);
    canvas.drawCircle(rightSpeaker, 7, speakerPaint);

    // Soundstage arc
    final path = Path()
      ..moveTo(leftSpeaker.dx, leftSpeaker.dy)
      ..quadraticBezierTo(center.dx, center.dy - 55.0 - depth * 20.0, rightSpeaker.dx, rightSpeaker.dy);

    final arcPaint = Paint()
      ..color = (isEnabled ? accentColor : Colors.grey).withOpacity(isEnabled ? (0.3 + 0.4 * intensity) : 0.2)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    canvas.drawPath(path, arcPaint);
  }

  @override
  bool shouldRepaint(covariant _SoundstagePainter oldDelegate) {
    return oldDelegate.isEnabled != isEnabled ||
        oldDelegate.intensity != intensity ||
        oldDelegate.width != width ||
        oldDelegate.depth != depth ||
        oldDelegate.accentColor != accentColor;
  }
}
