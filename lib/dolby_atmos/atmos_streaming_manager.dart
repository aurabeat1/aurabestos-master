import 'package:http/http.dart' as http;

import 'hls_inspector.dart';
import 'atmos_player.dart';

class AtmosStreamingManager {
  final AtmosPlayerService player;
  final http.Client _httpClient;

  AtmosStreamInfo? _lastStreamInfo;
  String? _activeStreamUrl;
  bool _isAtmosSource = false;
  bool _is51Fallback = false;
  bool _isStereoFallback = false;

  AtmosStreamingManager({
    AtmosPlayerService? playerService,
    http.Client? httpClient,
  })  : player = playerService ?? AtmosPlayerService(),
        _httpClient = httpClient ?? http.Client();

  AtmosStreamInfo? get lastStreamInfo => _lastStreamInfo;
  String? get activeStreamUrl => _activeStreamUrl;
  bool get isAtmosSource => _isAtmosSource;
  bool get is51Fallback => _is51Fallback;
  bool get isStereoFallback => _isStereoFallback;

  Future<AtmosStreamInfo> inspectStream(
    String manifestUrl,
  ) async {
    final response = await _httpClient.get(
      Uri.parse(manifestUrl),
    );

    if (response.statusCode != 200) {
      throw Exception(
        'Unable to retrieve HLS manifest (HTTP ${response.statusCode})',
      );
    }

    final info = HlsAtmosInspector.inspect(
      response.body,
    );

    _lastStreamInfo = info;
    return info;
  }

  Future<void> playAuthorizedStream(
    String manifestUrl, {
    String? title,
    String? artist,
    String? album,
    double? durationSeconds,
    bool allowFallback = true,
  }) async {
    final info = await inspectStream(
      manifestUrl,
    );

    String playUrl = manifestUrl;
    _isAtmosSource = false;
    _is51Fallback = false;
    _isStereoFallback = false;

    if (info.isAtmosCandidate) {
      // 1. Dolby Atmos E-AC-3 JOC
      _isAtmosSource = true;
      final atmosVariant = info.variants.cast<HlsAudioVariant?>().firstWhere(
        (v) => v != null && v.isAtmos,
        orElse: () => null,
      );
      if (atmosVariant != null && !atmosVariant.uri.startsWith('http')) {
        playUrl = _resolveRelativeUri(manifestUrl, atmosVariant.uri);
      } else if (atmosVariant != null) {
        playUrl = atmosVariant.uri;
      }
    } else if (info.isDolbyDigitalPlus) {
      // 2. Compatible Dolby 5.1
      _is51Fallback = true;
      final d51Variant = info.variants.cast<HlsAudioVariant?>().firstWhere(
        (v) => v != null && v.isDolby51,
        orElse: () => null,
      );
      if (d51Variant != null && !d51Variant.uri.startsWith('http')) {
        playUrl = _resolveRelativeUri(manifestUrl, d51Variant.uri);
      } else if (d51Variant != null) {
        playUrl = d51Variant.uri;
      }
    } else if (allowFallback && info.variants.any((v) => v.isStereo)) {
      // 3. Stereo AAC fallback
      _isStereoFallback = true;
      final stereoVariant = info.variants.firstWhere((v) => v.isStereo);
      if (!stereoVariant.uri.startsWith('http')) {
        playUrl = _resolveRelativeUri(manifestUrl, stereoVariant.uri);
      } else {
        playUrl = stereoVariant.uri;
      }
    } else if (!info.isDolbyDigitalPlus) {
      // 4. Clear playback error
      throw Exception(
        'E-AC-3 stream not found',
      );
    }

    _activeStreamUrl = playUrl;

    await player.load(
      playUrl,
      title: title,
      artist: artist,
      album: album,
      durationSeconds: durationSeconds,
    );

    await player.play();
  }

  String _resolveRelativeUri(String baseUri, String relative) {
    try {
      final base = Uri.parse(baseUri);
      return base.resolve(relative).toString();
    } catch (_) {
      return relative;
    }
  }

  Future<void> stop() async {
    await player.pause();
  }

  Future<void> dispose() async {
    await player.dispose();
    _httpClient.close();
  }
}
