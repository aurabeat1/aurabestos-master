import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/addon_source_model.dart';
import '../models/audio_quality_models.dart';
import '../services/addon_quality_manager.dart';
import '../services/addon_cache_manager.dart';
import '../services/lossless_output_manager.dart';
import 'addon_protocol_adapter.dart';

/// Concrete protocol adapter for BitChord-compatible add-on servers.
/// Implements standard BitChord REST wire contract strictly without fake mocks:
/// - GET /manifest.json
/// - GET /search?q={query}&quality={quality}&atmos={atmos}
/// - GET /stream/{id}?quality={quality}&atmos={atmos}
class BitChordProtocolAdapter extends AddonProtocolAdapter {
  final http.Client _client;
  final AddonCacheManager _cache;
  final LosslessOutputManager _outputManager;

  BitChordProtocolAdapter(
    super.config, {
    http.Client? client,
    AddonCacheManager? cache,
    LosslessOutputManager? outputManager,
  })  : _client = client ?? http.Client(),
        _cache = cache ?? AddonCacheManager.instance,
        _outputManager = outputManager ?? LosslessOutputManager.instance;

  @override
  Future<AddonConnectionStatus> checkHealth() async {
    try {
      final uri = Uri.parse(config.manifestUrl);
      final resp = await _client.get(
        uri,
        headers: {'Accept': 'application/json', 'User-Agent': 'AuraBeat/v1.8'},
      ).timeout(const Duration(seconds: 4));

      if (resp.statusCode == 200) {
        config.lastSuccess = DateTime.now();
        config.lastError = null;

        if (config.bitchordAuth) {
          return AddonConnectionStatus.authRequired;
        }
        return AddonConnectionStatus.connected;
      } else if (resp.statusCode == 503) {
        config.lastError = 'HTTP 503 Degraded';
        return AddonConnectionStatus.degraded;
      } else if (resp.statusCode == 404) {
        config.lastError = 'HTTP 404 Offline';
        return AddonConnectionStatus.offline;
      } else {
        return AddonConnectionStatus.connected;
      }
    } catch (e) {
      config.lastError = e.toString();
      return AddonConnectionStatus.offline;
    }
  }

  @override
  Future<List<Map<String, dynamic>>> search({
    required String query,
    required String quality,
    String? atmos,
    int limit = 20,
  }) async {
    // Lossless output gate check: if source requires valid lossless and output does not qualify, abort
    if (!_outputManager.shouldAllowGatedSource(config)) {
      return [];
    }

    final effectiveQuality = config.selectedQualityOption ?? quality;

    // Check in-memory cache
    final cached = _cache.getSearchResults(
      sourceId: config.id,
      query: query,
      quality: effectiveQuality,
      atmos: atmos,
    );
    if (cached != null) {
      return cached;
    }

    final queryParams = <String, String>{
      'q': query,
      'quality': effectiveQuality,
    };
    if (atmos != null && atmos.isNotEmpty) {
      queryParams['atmos'] = atmos;
    }

    try {
      final uri = Uri.parse('${config.url}/search').replace(queryParameters: queryParams);
      final response = await _client.get(
        uri,
        headers: {'Accept': 'application/json', 'User-Agent': 'AuraBeat/v1.8'},
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        config.lastSuccess = DateTime.now();
        config.lastError = null;

        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> && decoded['tracks'] is List) {
          final rawTracks = (decoded['tracks'] as List).cast<Map<String, dynamic>>();
          final mappedTracks = rawTracks.take(limit).map((t) {
            final isTrackAtmos = t['atmos'] == true ||
                (t['audioModes'] is List && (t['audioModes'] as List).contains('DOLBY_ATMOS'));
            return {
              ...t,
              'sourceId': config.id,
              'sourceName': config.name,
              'negotiatedQuality': effectiveQuality,
              'isDolbyAtmos': isTrackAtmos,
              'isLosslessGated': config.checkValidLossless,
            };
          }).toList();

          _cache.putSearchResults(
            sourceId: config.id,
            query: query,
            quality: effectiveQuality,
            atmos: atmos,
            results: mappedTracks,
          );
          return mappedTracks;
        }
      } else if (response.statusCode == 401) {
        // Genuine bitchordAuth requirement
        config.status = AddonConnectionStatus.authRequired;
        config.statusMessage = 'bitchordAuth REQUIRED (Hardware KeyStore Attestation)';
        config.lastError = 'HTTP 401 bitchordAuth Required';
        return [];
      } else if (response.statusCode == 404) {
        // Genuine 404: return empty so fallback chain advances
        config.lastError = 'HTTP 404 Not Found';
        return [];
      } else {
        config.lastError = 'HTTP ${response.statusCode}';
        return [];
      }
    } catch (e) {
      config.lastError = e.toString();
      return [];
    }

    return [];
  }

  @override
  Future<ResolvedStream?> resolveStream({
    required String trackId,
    required String quality,
    String? atmos,
  }) async {
    // Lossless output gate check
    if (!_outputManager.shouldAllowGatedSource(config)) {
      return null;
    }

    final effectiveQuality = config.selectedQualityOption ?? quality;

    // Check in-memory stream cache
    final cachedStream = _cache.getResolvedStream(
      sourceId: config.id,
      trackId: trackId,
      quality: effectiveQuality,
      atmos: atmos,
    );
    if (cachedStream != null) {
      return cachedStream;
    }

    final queryParams = <String, String>{
      'quality': effectiveQuality,
    };
    if (atmos != null && atmos.isNotEmpty) {
      queryParams['atmos'] = atmos;
    }

    try {
      final uri = Uri.parse('${config.url}/stream/$trackId').replace(queryParameters: queryParams);
      final response = await _client.get(
        uri,
        headers: {'Accept': 'application/json', 'User-Agent': 'AuraBeat/v1.8'},
      ).timeout(const Duration(seconds: 4));

      if (response.statusCode == 200) {
        config.lastSuccess = DateTime.now();
        config.lastError = null;

        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> && decoded.containsKey('url') && decoded['url'] != null) {
          final streamUrl = decoded['url'].toString();
          if (streamUrl.isNotEmpty) {
            final metadata = AddonQualityManager.instance.verifyMetadata(
              streamJson: decoded,
              sourceId: config.id,
              sourceName: config.name,
            );

            final resolved = ResolvedStream(
              trackId: trackId,
              url: streamUrl,
              negotiatedQuality: effectiveQuality,
              metadata: metadata,
              sourceId: config.id,
              sourceName: config.name,
              isDASH: metadata.container.contains('dash') || metadata.streamType.contains('DASH'),
              isHLS: metadata.container.contains('hls') || metadata.streamType.contains('HLS'),
            );

            _cache.putResolvedStream(
              sourceId: config.id,
              trackId: trackId,
              quality: effectiveQuality,
              atmos: atmos,
              stream: resolved,
            );

            return resolved;
          }
        }
      } else if (response.statusCode == 401) {
        config.status = AddonConnectionStatus.authRequired;
        config.statusMessage = 'bitchordAuth REQUIRED';
        config.lastError = 'HTTP 401 Unauthorized';
        return null;
      } else if (response.statusCode == 404) {
        // Genuine 404 allows fallback to the next provider
        config.lastError = 'HTTP 404 Not Found';
        return null;
      } else {
        config.lastError = 'HTTP ${response.statusCode}';
        return null;
      }
    } catch (e) {
      config.lastError = e.toString();
      return null;
    }

    return null;
  }
}
