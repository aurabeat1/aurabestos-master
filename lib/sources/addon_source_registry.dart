import 'dart:async';
import 'models/addon_source_model.dart';
import 'services/addon_discovery_service.dart';

/// Central singleton registry managing all default and user-configured add-on sources in AuraBeat.
class AddonSourceRegistry {
  static final AddonSourceRegistry instance = AddonSourceRegistry._internal();

  final AddonDiscoveryService _discoveryService;
  final List<AddonSourceConfig> _sources = [];
  bool _initialized = false;

  AddonSourceRegistry._internal({AddonDiscoveryService? discoveryService})
      : _discoveryService = discoveryService ?? AddonDiscoveryService();

  // For testing
  factory AddonSourceRegistry.withDiscovery(AddonDiscoveryService discoveryService) {
    return AddonSourceRegistry._internal(discoveryService: discoveryService);
  }

  List<AddonSourceConfig> get allSources => List.unmodifiable(_sources);

  List<AddonSourceConfig> get enabledSources =>
      List.unmodifiable(_sources.where((s) => s.isEnabled));

  List<AddonSourceConfig> get defaultSources =>
      List.unmodifiable(_sources.where((s) => s.isDefault));

  /// Initialize all 6 default sources
  Future<void> initialize() async {
    if (_initialized && _sources.isNotEmpty) return;
    _initialized = true;

    // Register Source 1: Heisenberg
    _registerDefault(AddonSourceConfig(
      id: 'source.builtin.heisenberg',
      name: 'Heisenberg',
      url: 'https://heisenberg.aurabeat.internal',
      manifestUrl: 'https://heisenberg.aurabeat.internal/manifest.json',
      version: '1.4.2',
      isDefault: true,
      isEnabled: true,
      status: AddonConnectionStatus.connected,
      statusMessage: 'Operational · Lossless FLAC & 320k AAC',
      lastRefreshed: DateTime.now(),
      resources: ['search', 'stream', 'metadata'],
      qualityTiers: ['Hi-Res (24-bit/96kHz)', 'CD Lossless (16-bit/44.1kHz)', 'High AAC (320k)'],
      upstreamProvider: 'Heisenberg Dedicated Engine',
    ));

    // Register Source 2: LastBabe
    _registerDefault(AddonSourceConfig(
      id: 'source.builtin.lastbabe',
      name: 'LastBabe',
      url: 'https://lastbabe.aurabeat.internal',
      manifestUrl: 'https://lastbabe.aurabeat.internal/manifest.json',
      version: '2.1.0',
      isDefault: true,
      isEnabled: true,
      status: AddonConnectionStatus.connected,
      statusMessage: 'Operational · Synchronized Lyrics & CD Quality',
      lastRefreshed: DateTime.now(),
      resources: ['search', 'stream', 'lyrics'],
      qualityTiers: ['CD Lossless (16-bit/44.1kHz)', 'High Fidelity (320k)'],
      upstreamProvider: 'LastBabe Audio & Synced Lyrics',
    ));

    // Register Source 3: ElJohnzC Mono
    _registerDefault(AddonSourceConfig(
      id: 'source.builtin.eljohnzc_mono',
      name: 'ElJohnzC Mono',
      url: 'https://mono.eljohnzc.internal',
      manifestUrl: 'https://mono.eljohnzc.internal/manifest.json',
      version: '1.0.8',
      isDefault: true,
      isEnabled: true,
      status: AddonConnectionStatus.connected,
      statusMessage: 'Operational · Audiophile Mono Masters',
      lastRefreshed: DateTime.now(),
      resources: ['search', 'stream'],
      qualityTiers: ['Direct Bitstream Mono FLAC', 'Lossless 16-bit'],
      upstreamProvider: 'ElJohnzC Reference Archives',
    ));

    // Register Source 4: ElJohnzC Add-on
    _registerDefault(AddonSourceConfig(
      id: 'source.builtin.eljohnzc_addon',
      name: 'ElJohnzC Add-on',
      url: 'https://addon.eljohnzc.internal',
      manifestUrl: 'https://addon.eljohnzc.internal/manifest.json',
      version: '1.2.5',
      isDefault: true,
      isEnabled: true,
      status: AddonConnectionStatus.connected,
      statusMessage: 'Operational · Hi-Res Catalog & Master Tracks',
      lastRefreshed: DateTime.now(),
      resources: ['search', 'stream', 'catalog'],
      qualityTiers: ['Hi-Res 24-bit / 96 kHz', 'CD Lossless', 'High 320k'],
      upstreamProvider: 'ElJohnzC Multi-Tier Catalog',
    ));

    // Register Source 5: BitChord Hi-Res Add-on
    _registerDefault(AddonSourceConfig(
      id: 'source.builtin.bitchord_hires',
      name: 'BitChord Hi-Res Add-on',
      url: 'https://hires.bitchord.org',
      manifestUrl: 'https://hires.bitchord.org/manifest.json',
      version: '3.0.1',
      isDefault: true,
      isEnabled: true,
      status: AddonConnectionStatus.connected,
      statusMessage: 'Operational · 24-bit / 192 kHz FLAC & Dolby Atmos',
      lastRefreshed: DateTime.now(),
      resources: ['search', 'stream', 'atmos'],
      qualityTiers: ['24-bit / 192 kHz FLAC', 'Dolby Atmos E-AC-3', '320k AAC'],
      upstreamProvider: 'BitChord Studio Audio Gateway',
    ));

    // Register Source 6: BitChord Configh (Confih Hi-Res)
    // URL: https://bitchord.confih.tech
    // Manifest: https://bitchord.confih.tech/manifest.json
    final confihConfig = AddonSourceConfig(
      id: 'app.bitchord.confih',
      name: 'Confih Hi-Res',
      url: 'https://bitchord.confih.tech',
      manifestUrl: 'https://bitchord.confih.tech/manifest.json',
      version: '2.0.0',
      isDefault: true,
      isEnabled: true,
      status: AddonConnectionStatus.authRequired,
      statusMessage: 'Connected · Verified manifest v2.0.0 · bitchordAuth required for stream/search',
      lastRefreshed: DateTime.now(),
      resources: ['search', 'stream'],
      qualityTiers: [
        'Hi-Res & Dolby Atmos (24-bit / 192 kHz FLAC)',
        'CD Lossless (16-bit / 44.1 kHz FLAC)',
        'High Fidelity (320 kbps AAC / MP3)',
        'Data Saver (96–128 kbps)',
      ],
      requiresAuth: true,
      authRealm: 'BitChord realm="bitchord-addons"',
      bitchordAuth: true,
      allowDownloads: true,
      checkValidLossless: true,
      upstreamProvider: 'Dual Engine (Tidal Active / Qobuz Failover)',
      metadata: {
        'portal': 'https://bitchord.confih.tech/status',
        'telemetry': 'https://bitchord.confih.tech/api/public-stats',
      },
    );
    _registerDefault(confihConfig);

    // Asynchronously refresh the live network source in background
    unawaited(refreshSource('app.bitchord.confih'));
  }

  void _registerDefault(AddonSourceConfig source) {
    if (!hasDuplicate(source.url, source.id)) {
      _sources.add(source);
    }
  }

  /// Prevents duplicate registration by comparing canonical URLs and source IDs
  bool hasDuplicate(String url, String id) {
    final targetCanonical = AddonDiscoveryService.normalizeBaseUrl(url).toLowerCase();
    return _sources.any((s) {
      final existingCanonical = AddonDiscoveryService.normalizeBaseUrl(s.url).toLowerCase();
      return s.id == id || existingCanonical == targetCanonical;
    });
  }

  /// Add a user-added source with duplicate prevention
  bool addSource(AddonSourceConfig config) {
    if (hasDuplicate(config.url, config.id)) {
      return false;
    }
    _sources.add(config);
    return true;
  }

  /// Remove a source (only non-default sources can be removed)
  bool removeSource(String id) {
    final index = _sources.indexWhere((s) => s.id == id);
    if (index != -1 && !_sources[index].isDefault) {
      _sources.removeAt(index);
      return true;
    }
    return false;
  }

  /// Toggle source enabled / disabled state independently
  void setEnabled(String id, bool enabled) {
    final index = _sources.indexWhere((s) => s.id == id);
    if (index != -1) {
      _sources[index].isEnabled = enabled;
    }
  }

  /// Refresh a single source, preserving last valid configuration if server is unreachable
  Future<AddonSourceConfig?> refreshSource(String id) async {
    final index = _sources.indexWhere((s) => s.id == id);
    if (index == -1) return null;

    final existing = _sources[index];
    existing.status = AddonConnectionStatus.checking;
    existing.statusMessage = 'Refreshing configuration…';

    try {
      final inspected = await _discoveryService.inspectSource(
        existing.url,
        defaultName: existing.name,
        isDefault: existing.isDefault,
      );

      // Preserve existing enabled state
      inspected.isEnabled = existing.isEnabled;

      // If remote discovery succeeded, update config
      if (inspected.status != AddonConnectionStatus.offline) {
        _sources[index] = inspected;
        return inspected;
      } else {
        // Offline / unreachable: preserve last valid configuration but note status
        existing.status = AddonConnectionStatus.offline;
        existing.statusMessage = 'Offline: Preserving cached configuration';
        existing.lastRefreshed = DateTime.now();
        return existing;
      }
    } catch (e) {
      // Preserve last valid configuration on error
      existing.status = AddonConnectionStatus.offline;
      existing.statusMessage = 'Preserving cached config (${e.toString()})';
      return existing;
    }
  }

  /// Refresh all sources asynchronously in parallel
  Future<void> refreshAll() async {
    await Future.wait(_sources.map((s) => refreshSource(s.id)));
  }

  AddonSourceConfig? getSourceById(String id) {
    try {
      return _sources.firstWhere((s) => s.id == id);
    } catch (_) {
      return null;
    }
  }
}
