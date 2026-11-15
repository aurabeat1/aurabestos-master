import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/addon_source_model.dart';

/// Service responsible for discovering, inspecting, validating, and health-checking
/// remote add-on sources over HTTPS.
class AddonDiscoveryService {
  final http.Client _client;

  AddonDiscoveryService({http.Client? client}) : _client = client ?? http.Client();

  /// Normalizes base URL, stripping trailing slashes or manifest.json suffixes
  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.toLowerCase().endsWith('/manifest.json')) {
      trimmed = trimmed.substring(0, trimmed.length - 14);
    }
    return trimmed;
  }

  /// Inspects a remote URL and returns verified AddonSourceConfig and capabilities
  Future<AddonSourceConfig> inspectSource(String rawUrl, {String? defaultName, bool isDefault = false}) async {
    final baseUrl = normalizeBaseUrl(rawUrl);
    final manifestUrl = '$baseUrl/manifest.json';

    Map<String, dynamic>? manifestJson;
    String? id;
    String? name;
    String version = '1.0.0';
    List<String> resources = ['search', 'stream'];
    List<String> qualityTiers = ['Hi-Res (24-bit)', 'Lossless (16-bit)'];
    List<ManifestQualityOption> qualityOptions = [];
    String? defaultQualityOption;
    Map<String, dynamic> rawSettings = {};
    bool requiresAuth = false;
    String? authRealm;
    bool bitchordAuth = false;
    bool allowDownloads = true;
    bool checkValidLossless = false;
    String? upstreamProvider;
    Map<String, dynamic> metadata = {};

    AddonConnectionStatus status = AddonConnectionStatus.connected;
    String statusMessage = 'Operational';

    try {
      // 1. Probe the root endpoint
      final rootUri = Uri.parse(baseUrl);
      final rootResponse = await _client.get(
        rootUri,
        headers: {'Accept': 'application/json', 'User-Agent': 'AuraBeat/5.0'},
      ).timeout(const Duration(seconds: 5));

      if (rootResponse.statusCode == 200) {
        try {
          final rootJson = jsonDecode(rootResponse.body) as Map<String, dynamic>;
          metadata['root'] = rootJson;
          if (rootJson.containsKey('addon')) {
            name = rootJson['addon']?.toString();
          }
          if (rootJson.containsKey('version')) {
            version = rootJson['version']?.toString() ?? version;
          }
          if (rootJson.containsKey('resources') && rootJson['resources'] is List) {
            resources = (rootJson['resources'] as List).map((e) => e.toString()).toList();
          }
        } catch (_) {
          // Non-JSON root is acceptable if manifest.json exists
        }
      }

      // 2. Fetch manifest.json
      final manifestUri = Uri.parse(manifestUrl);
      final manifestResponse = await _client.get(
        manifestUri,
        headers: {'Accept': 'application/json', 'User-Agent': 'AuraBeat/5.0'},
      ).timeout(const Duration(seconds: 5));

      if (manifestResponse.statusCode == 200) {
        try {
          manifestJson = jsonDecode(manifestResponse.body) as Map<String, dynamic>;
          metadata['manifest'] = manifestJson;

          id = manifestJson['id']?.toString();
          name = manifestJson['name']?.toString() ?? name;
          version = manifestJson['version']?.toString() ?? version;

          if (manifestJson.containsKey('resources') && manifestJson['resources'] is List) {
            resources = (manifestJson['resources'] as List).map((e) => e.toString()).toList();
          }

          if (manifestJson.containsKey('bitchordAuth')) {
            bitchordAuth = manifestJson['bitchordAuth'] == true || manifestJson['bitchordAuth'] == 1;
            requiresAuth = bitchordAuth;
          }

          if (manifestJson.containsKey('allowDownloads')) {
            allowDownloads = manifestJson['allowDownloads'] == 1 || manifestJson['allowDownloads'] == true;
          }

          if (manifestJson.containsKey('checkValidLossless')) {
            checkValidLossless = manifestJson['checkValidLossless'] == 1 || manifestJson['checkValidLossless'] == true;
          }

          if (manifestJson.containsKey('settings') && manifestJson['settings'] is List) {
            final settingsList = manifestJson['settings'] as List;
            for (final s in settingsList) {
              if (s is Map) {
                if (s['key'] != null) {
                  rawSettings[s['key'].toString()] = s;
                }
                if (s['key'] == 'quality' && s['options'] is List) {
                  defaultQualityOption = s['default']?.toString();
                  qualityOptions = (s['options'] as List)
                      .whereType<Map<String, dynamic>>()
                      .map((opt) => ManifestQualityOption(
                            value: opt['value']?.toString() ?? '',
                            label: opt['label']?.toString() ?? opt['value']?.toString() ?? '',
                          ))
                      .where((opt) => opt.value.isNotEmpty)
                      .toList();

                  // Legacy string labels for backward compatibility
                  qualityTiers = (s['options'] as List)
                      .map((opt) => opt is Map ? (opt['label']?.toString() ?? opt['value']?.toString() ?? '') : opt.toString())
                      .where((e) => e.isNotEmpty)
                      .toList();
                }
              }
            }
          }
        } catch (e) {
          metadata['manifest_parse_error'] = e.toString();
        }
      }

      // 3. Probe public stats / telemetry if available
      try {
        final statsUri = Uri.parse('$baseUrl/api/public-stats');
        final statsResponse = await _client.get(
          statsUri,
          headers: {'Accept': 'application/json', 'User-Agent': 'AuraBeat/5.0'},
        ).timeout(const Duration(seconds: 3));

        if (statsResponse.statusCode == 200) {
          final statsJson = jsonDecode(statsResponse.body) as Map<String, dynamic>;
          metadata['stats'] = {
            'total_requests': statsJson['traffic']?['total_requests'],
            'total_searches': statsJson['traffic']?['total_searches'],
            'total_streams': statsJson['traffic']?['total_streams'],
            'avg_response_ms': statsJson['traffic']?['avg_response_ms'],
            'active_now': statsJson['users']?['active_now'],
          };
          final tidal = statsJson['services']?['tidal']?['online'] == true;
          final qobuz = statsJson['services']?['qobuz']?['online'] == true;
          if (tidal && qobuz) {
            upstreamProvider = 'Dual Engine (Tidal Active / Qobuz Active)';
          } else if (tidal) {
            upstreamProvider = 'Dual Engine (Tidal Active / Qobuz Degraded)';
          } else if (qobuz) {
            upstreamProvider = 'Dual Engine (Qobuz Active / Tidal Degraded)';
          }
        }
      } catch (_) {
        // Stats probe is optional telemetry
      }

      // 4. Test search endpoint to verify authentication enforcement
      try {
        final searchUri = Uri.parse('$baseUrl/search?q=probe');
        final searchResponse = await _client.get(
          searchUri,
          headers: {'Accept': 'application/json', 'User-Agent': 'AuraBeat/5.0'},
        ).timeout(const Duration(seconds: 3));

        if (searchResponse.statusCode == 401) {
          final authHeader = searchResponse.headers['www-authenticate'];
          if (authHeader != null && authHeader.contains('realm=')) {
            authRealm = authHeader;
          }
          requiresAuth = true;
          status = AddonConnectionStatus.authRequired;
          statusMessage = 'Verified manifest v$version · bitchordAuth realm required';
        } else if (searchResponse.statusCode == 200) {
          status = AddonConnectionStatus.connected;
          statusMessage = 'Connected · Manifest v$version verified';
        } else {
          status = AddonConnectionStatus.connected;
          statusMessage = 'Connected (HTTP ${searchResponse.statusCode})';
        }
      } catch (e) {
        if (manifestJson != null) {
          status = AddonConnectionStatus.connected;
          statusMessage = 'Verified manifest v$version';
        }
      }
    } catch (e) {
      status = AddonConnectionStatus.offline;
      statusMessage = 'Offline: ${e.toString()}';
    }

    final finalId = id ?? 'source.${baseUrl.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_')}';
    final finalName = name ?? defaultName ?? 'Remote Add-on';

    return AddonSourceConfig(
      id: finalId,
      name: finalName,
      url: baseUrl,
      manifestUrl: manifestUrl,
      version: version,
      isDefault: isDefault,
      isEnabled: true,
      status: status,
      statusMessage: statusMessage,
      lastRefreshed: DateTime.now(),
      resources: resources,
      qualityTiers: qualityTiers,
      qualityOptions: qualityOptions,
      selectedQualityOption: defaultQualityOption,
      requiresAuth: requiresAuth,
      authRealm: authRealm ?? (bitchordAuth ? 'BitChord realm="bitchord-addons"' : null),
      bitchordAuth: bitchordAuth,
      allowDownloads: allowDownloads,
      checkValidLossless: checkValidLossless,
      upstreamProvider: upstreamProvider,
      rawSettings: rawSettings,
      metadata: metadata,
    );
  }
}
