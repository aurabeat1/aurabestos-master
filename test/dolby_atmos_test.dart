import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:aurabeat/dolby_atmos/hls_inspector.dart';
import 'package:aurabeat/dolby_atmos/atmos_player.dart';
import 'package:aurabeat/dolby_atmos/atmos_streaming_manager.dart';
import 'package:aurabeat/dolby_atmos/atmos_badge.dart';
import 'package:aurabeat/dolby_atmos/atmos_diagnostic_screen.dart';

class MockAtmosPlayerService extends AtmosPlayerService {
  bool isLoaded = false;
  bool isPlaying = false;
  String? lastLoadedUrl;
  double? lastSeekSeconds;
  bool isDisposed = false;

  @override
  Future<bool> load(
    String url, {
    String? title,
    String? artist,
    String? album,
    double? durationSeconds,
  }) async {
    lastLoadedUrl = url;
    isLoaded = true;
    return true;
  }

  @override
  Future<void> play() async {
    isPlaying = true;
  }

  @override
  Future<void> pause() async {
    isPlaying = false;
  }

  @override
  Future<void> seek(double seconds) async {
    lastSeekSeconds = seconds;
  }

  @override
  Future<Map<String, dynamic>> status() async {
    return {
      'loaded': isLoaded,
      'playing': isPlaying,
      'status': isPlaying ? 'playing' : 'ready',
      'currentTime': 12.0,
      'duration': 240.0,
    };
  }

  @override
  Future<void> dispose() async {
    isDisposed = true;
    isPlaying = false;
    isLoaded = false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AuraBeat Dolby Atmos — Complete HLS & Stream Detection Tests', () {
    test('1. Valid E-AC-3 JOC HLS source is recognized as genuine Atmos candidate', () {
      const manifest = '''
#EXTM3U
#EXT-X-VERSION:7
#EXT-X-STREAM-INF:BANDWIDTH=768000,CODECS="ec-3",CHANNELS="16/JOC"
atmos/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=384000,CODECS="ec-3",CHANNELS="6"
surround/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=256000,CODECS="mp4a.40.2",CHANNELS="2"
stereo/index.m3u8
''';

      final info = HlsAtmosInspector.inspect(manifest);

      expect(info.isDolbyDigitalPlus, isTrue);
      expect(info.hasJocMetadata, isTrue);
      expect(info.isAtmosCandidate, isTrue);
      expect(info.codec.toLowerCase().contains('ec-3'), isTrue);
      expect(info.channels.contains('JOC'), isTrue);
      expect(info.variants.length, equals(3));
      expect(info.variants[0].isAtmos, isTrue);
      expect(info.variants[1].isDolby51, isTrue);
      expect(info.variants[2].isStereo, isTrue);
    });

    test('2. E-AC-3 without JOC metadata is recognized as Dolby Digital Plus but NOT Atmos candidate', () {
      const manifest = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=384000,CODECS="ec-3",CHANNELS="6"
surround/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=256000,CODECS="mp4a.40.2",CHANNELS="2"
stereo/index.m3u8
''';

      final info = HlsAtmosInspector.inspect(manifest);

      expect(info.isDolbyDigitalPlus, isTrue);
      expect(info.hasJocMetadata, isFalse);
      expect(info.isAtmosCandidate, isFalse);
    });

    test('3. Standard AAC Stereo manifest is correctly identified as non-Atmos non-EAC3', () {
      const manifest = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=256000,CODECS="mp4a.40.2",CHANNELS="2"
stereo_high.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=128000,CODECS="mp4a.40.2",CHANNELS="2"
stereo_med.m3u8
''';

      final info = HlsAtmosInspector.inspect(manifest);

      expect(info.isDolbyDigitalPlus, isFalse);
      expect(info.hasJocMetadata, isFalse);
      expect(info.isAtmosCandidate, isFalse);
      expect(info.variants.every((v) => v.isStereo), isTrue);
    });

    test('4. Handles EXT-X-MEDIA:TYPE=AUDIO with audio groups', () {
      const manifest = '''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio-atmos",NAME="Dolby Atmos",DEFAULT=YES,AUTOSELECT=YES,CHANNELS="16/JOC",CODECS="ec-3",URI="atmos/rendition.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio-surround",NAME="5.1 Surround",DEFAULT=NO,AUTOSELECT=YES,CHANNELS="6",CODECS="ec-3",URI="51/rendition.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio-stereo",NAME="Stereo",DEFAULT=NO,AUTOSELECT=YES,CHANNELS="2",CODECS="mp4a.40.2",URI="stereo/rendition.m3u8"
''';

      final info = HlsAtmosInspector.inspect(manifest);

      expect(info.isDolbyDigitalPlus, isTrue);
      expect(info.hasJocMetadata, isTrue);
      expect(info.isAtmosCandidate, isTrue);
      expect(info.variants.length, equals(3));
      expect(info.variants.first.isAtmos, isTrue);
      expect(info.variants.first.uri, equals('atmos/rendition.m3u8'));
    });

    test('5. Fallback selection hierarchy follows specification (Atmos -> 5.1 -> Stereo)', () {
      const variantsWithAll = [
        HlsAudioVariant(uri: 's.m3u8', codec: 'mp4a.40.2', channels: '2', bandwidth: 256000, isAtmos: false, isDolby51: false, isStereo: true),
        HlsAudioVariant(uri: 'a.m3u8', codec: 'ec-3', channels: '16/JOC', bandwidth: 768000, isAtmos: true, isDolby51: false, isStereo: false),
        HlsAudioVariant(uri: 'd.m3u8', codec: 'ec-3', channels: '6', bandwidth: 384000, isAtmos: false, isDolby51: true, isStereo: false),
      ];

      final selected1 = HlsAtmosInspector.selectFallbackVariant(variantsWithAll);
      expect(selected1?.isAtmos, isTrue);
      expect(selected1?.uri, equals('a.m3u8'));

      // If no Atmos variant, fall back to 5.1
      final variantsWithoutAtmos = [
        HlsAudioVariant(uri: 's.m3u8', codec: 'mp4a.40.2', channels: '2', bandwidth: 256000, isAtmos: false, isDolby51: false, isStereo: true),
        HlsAudioVariant(uri: 'd.m3u8', codec: 'ec-3', channels: '6', bandwidth: 384000, isAtmos: false, isDolby51: true, isStereo: false),
      ];
      final selected2 = HlsAtmosInspector.selectFallbackVariant(variantsWithoutAtmos);
      expect(selected2?.isDolby51, isTrue);
      expect(selected2?.uri, equals('d.m3u8'));

      // If no 5.1 variant either, fall back to stereo
      final variantsStereoOnly = [
        HlsAudioVariant(uri: 's.m3u8', codec: 'mp4a.40.2', channels: '2', bandwidth: 256000, isAtmos: false, isDolby51: false, isStereo: true),
      ];
      final selected3 = HlsAtmosInspector.selectFallbackVariant(variantsStereoOnly);
      expect(selected3?.isStereo, isTrue);
      expect(selected3?.uri, equals('s.m3u8'));
    });
  });

  group('AuraBeat Dolby Atmos — AtmosStreamingManager Tests', () {
    test('6. inspectStream retrieves manifest over HTTP and parses correctly', () async {
      final mockClient = MockClient((request) async {
        if (request.url.toString() == 'https://audio.example/master.m3u8') {
          return http.Response(
            '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=768000,CODECS="ec-3",CHANNELS="16/JOC"\natmos/index.m3u8\n',
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final manager = AtmosStreamingManager(
        playerService: MockAtmosPlayerService(),
        httpClient: mockClient,
      );

      final info = await manager.inspectStream('https://audio.example/master.m3u8');
      expect(info.isAtmosCandidate, isTrue);
      expect(info.isDolbyDigitalPlus, isTrue);
      expect(info.hasJocMetadata, isTrue);
      expect(manager.lastStreamInfo, isNotNull);
    });

    test('7. inspectStream throws clear exception when HTTP request fails', () async {
      final mockClient = MockClient((request) async {
        return http.Response('Unauthorized', 401);
      });

      final manager = AtmosStreamingManager(
        playerService: MockAtmosPlayerService(),
        httpClient: mockClient,
      );

      expect(
        () => manager.inspectStream('https://audio.example/master.m3u8'),
        throwsA(isA<Exception>()),
      );
    });

    test('8. playAuthorizedStream resolves variant and invokes player for Atmos candidate', () async {
      final mockPlayer = MockAtmosPlayerService();
      final mockClient = MockClient((request) async {
        return http.Response(
          '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=768000,CODECS="ec-3",CHANNELS="16/JOC"\natmos/index.m3u8\n',
          200,
        );
      });

      final manager = AtmosStreamingManager(
        playerService: mockPlayer,
        httpClient: mockClient,
      );

      await manager.playAuthorizedStream('https://audio.example/master.m3u8', title: 'Midnight Signal');

      expect(mockPlayer.isLoaded, isTrue);
      expect(mockPlayer.isPlaying, isTrue);
      expect(manager.isAtmosSource, isTrue);
      expect(manager.is51Fallback, isFalse);
      expect(manager.activeStreamUrl, equals('https://audio.example/atmos/index.m3u8'));

      await manager.stop();
      expect(mockPlayer.isPlaying, isFalse);

      await manager.dispose();
      expect(mockPlayer.isDisposed, isTrue);
    });

    test('9. playAuthorizedStream throws Exception when manifest has no E-AC-3 and no fallback allowed', () async {
      final mockPlayer = MockAtmosPlayerService();
      final mockClient = MockClient((request) async {
        return http.Response(
          '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=128000,CODECS="none"\nempty.m3u8\n',
          200,
        );
      });

      final manager = AtmosStreamingManager(
        playerService: mockPlayer,
        httpClient: mockClient,
      );

      expect(
        () => manager.playAuthorizedStream('https://audio.example/master.m3u8', allowFallback: false),
        throwsA(predicate((e) => e.toString().contains('E-AC-3 stream not found'))),
      );
    });

    test('12. Apple Developer Reference HLS manifest (adv_dv_atmos) resolves E-AC-3 JOC candidate', () async {
      const appleManifestSample = '''
#EXTM3U
#EXT-X-VERSION:6
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aachev2-44-32",NAME="English",CHANNELS="2",URI="stereo32/prog_index.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="ac3-48-384",NAME="English",CHANNELS="6",URI="surround51/prog_index.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="ec3-48-768",NAME="English",CHANNELS="16/JOC",URI="Job932393e2-1e4f-4fdb-ab59-0d201f752656-107660254-Transcode_audio_full_en_atmos_0_1-en_audio/prog_index.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=3990516,CODECS="hvc1.2.20000000.L123.B0,ec-3",AUDIO="ec3-48-768"
video/prog_index.m3u8
''';

      final mockPlayer = MockAtmosPlayerService();
      final mockClient = MockClient((request) async {
        return http.Response(appleManifestSample, 200);
      });

      final manager = AtmosStreamingManager(
        playerService: mockPlayer,
        httpClient: mockClient,
      );

      await manager.playAuthorizedStream(
        'https://devstreaming-cdn.apple.com/videos/streaming/examples/adv_dv_atmos/main.m3u8',
        title: 'Apple Developer Dolby Atmos Reference Stream',
      );

      expect(manager.isAtmosSource, isTrue);
      expect(manager.is51Fallback, isFalse);
      expect(manager.isStereoFallback, isFalse);
      expect(mockPlayer.isLoaded, isTrue);
      expect(mockPlayer.isPlaying, isTrue);
      expect(
        mockPlayer.lastLoadedUrl,
        equals('https://devstreaming-cdn.apple.com/videos/streaming/examples/adv_dv_atmos/Job932393e2-1e4f-4fdb-ab59-0d201f752656-107660254-Transcode_audio_full_en_atmos_0_1-en_audio/prog_index.m3u8'),
      );
    });
  });

  group('AuraBeat Dolby Atmos — AtmosBadge UI Component Tests', () {
    testWidgets('10. AtmosBadge renders DOLBY ATMOS SOURCE when isAtmosSource is true', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AtmosBadge(isAtmosSource: true),
          ),
        ),
      );

      expect(find.text('DOLBY ATMOS SOURCE'), findsOneWidget);
      expect(find.byType(Container), findsWidgets);
    });

    testWidgets('11. AtmosBadge renders SizedBox.shrink() when isAtmosSource is false', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AtmosBadge(isAtmosSource: false),
          ),
        ),
      );

      expect(find.text('DOLBY ATMOS SOURCE'), findsNothing);
      expect(find.byType(SizedBox), findsOneWidget);
    });

    testWidgets('13. AtmosDiagnosticScreen renders 3 distinct statuses and telemetry rows', (tester) async {
      final mockPlayer = MockAtmosPlayerService();
      final manager = AtmosStreamingManager(playerService: mockPlayer);

      await tester.pumpWidget(
        MaterialApp(
          home: AtmosDiagnosticScreen(streamingManager: manager),
        ),
      );
      await tester.pumpAndSettle();

      // Verify the 3 distinct statuses are individually present
      expect(find.text('SOURCE VERIFIED'), findsOneWidget);
      expect(find.text('PLAYER PLAYING'), findsOneWidget);
      expect(find.text('ATMOS OUTPUT VERIFIED'), findsOneWidget);

      // Verify technical telemetry labels
      expect(find.text('Source Codec'), findsOneWidget);
      expect(find.text('JOC Metadata Detection'), findsOneWidget);
      expect(find.text('Source Bitrate'), findsOneWidget);
      expect(find.text('Sample Rate'), findsOneWidget);
      expect(find.text('Selected Audio Rendition'), findsOneWidget);
      expect(find.text('AVPlayer Status'), findsOneWidget);
      expect(find.text('Spatialization Permission'), findsOneWidget);
      expect(find.text('Current Audio Route'), findsOneWidget);
      expect(find.text('Output Verification Status'), findsOneWidget);
    });
  });
}
