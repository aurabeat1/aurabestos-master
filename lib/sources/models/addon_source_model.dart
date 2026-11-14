// AuraBeat Add-on Source Models
// Defines wire shapes, metadata, capabilities, quality tiers, and status for add-on sources.

enum AddonConnectionStatus {
  connected,
  authRequired,
  degraded,
  unreachable,
  offline,
  checking,
}

class AddonQualityTier {
  final String key;
  final String label;
  final String description;

  const AddonQualityTier({
    required this.key,
    required this.label,
    required this.description,
  });

  static const max = AddonQualityTier(
    key: 'max',
    label: 'Hi-Res & Dolby Atmos',
    description: '24-bit / 192–384 kHz FLAC / E-AC-3',
  );

  static const lossless = AddonQualityTier(
    key: 'lossless',
    label: 'CD Lossless',
    description: '16-bit / 44.1 kHz FLAC',
  );

  static const high = AddonQualityTier(
    key: 'high',
    label: 'High Fidelity',
    description: '320 kbps AAC / MP3',
  );

  static const low = AddonQualityTier(
    key: 'low',
    label: 'Data Saver',
    description: '96–128 kbps AAC',
  );
}

class AddonSourceConfig {
  final String id;
  final String name;
  final String url;
  final String manifestUrl;
  final String version;
  final bool isDefault;
  bool isEnabled;
  AddonConnectionStatus status;
  String statusMessage;
  DateTime? lastRefreshed;
  final List<String> resources;
  final List<String> qualityTiers;
  final bool requiresAuth;
  final String? authRealm;
  final bool bitchordAuth;
  final bool allowDownloads;
  final bool checkValidLossless;
  final String? upstreamProvider;
  final Map<String, dynamic> metadata;

  AddonSourceConfig({
    required this.id,
    required this.name,
    required this.url,
    required this.manifestUrl,
    required this.version,
    this.isDefault = false,
    this.isEnabled = true,
    this.status = AddonConnectionStatus.connected,
    this.statusMessage = 'Operational',
    this.lastRefreshed,
    this.resources = const ['search', 'stream'],
    this.qualityTiers = const ['Hi-Res (24-bit)', 'Lossless (16-bit)', 'High (320k)'],
    this.requiresAuth = false,
    this.authRealm,
    this.bitchordAuth = false,
    this.allowDownloads = true,
    this.checkValidLossless = true,
    this.upstreamProvider,
    this.metadata = const {},
  });

  AddonSourceConfig copyWith({
    String? id,
    String? name,
    String? url,
    String? manifestUrl,
    String? version,
    bool? isDefault,
    bool? isEnabled,
    AddonConnectionStatus? status,
    String? statusMessage,
    DateTime? lastRefreshed,
    List<String>? resources,
    List<String>? qualityTiers,
    bool? requiresAuth,
    String? authRealm,
    bool? bitchordAuth,
    bool? allowDownloads,
    bool? checkValidLossless,
    String? upstreamProvider,
    Map<String, dynamic>? metadata,
  }) {
    return AddonSourceConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      manifestUrl: manifestUrl ?? this.manifestUrl,
      version: version ?? this.version,
      isDefault: isDefault ?? this.isDefault,
      isEnabled: isEnabled ?? this.isEnabled,
      status: status ?? this.status,
      statusMessage: statusMessage ?? this.statusMessage,
      lastRefreshed: lastRefreshed ?? this.lastRefreshed,
      resources: resources ?? this.resources,
      qualityTiers: qualityTiers ?? this.qualityTiers,
      requiresAuth: requiresAuth ?? this.requiresAuth,
      authRealm: authRealm ?? this.authRealm,
      bitchordAuth: bitchordAuth ?? this.bitchordAuth,
      allowDownloads: allowDownloads ?? this.allowDownloads,
      checkValidLossless: checkValidLossless ?? this.checkValidLossless,
      upstreamProvider: upstreamProvider ?? this.upstreamProvider,
      metadata: metadata ?? this.metadata,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'manifestUrl': manifestUrl,
    'version': version,
    'isDefault': isDefault,
    'isEnabled': isEnabled,
    'status': status.name,
    'statusMessage': statusMessage,
    'lastRefreshed': lastRefreshed?.toIso8601String(),
    'resources': resources,
    'qualityTiers': qualityTiers,
    'requiresAuth': requiresAuth,
    'authRealm': authRealm,
    'bitchordAuth': bitchordAuth,
    'allowDownloads': allowDownloads,
    'checkValidLossless': checkValidLossless,
    'upstreamProvider': upstreamProvider,
    'metadata': metadata,
  };

  factory AddonSourceConfig.fromJson(Map<String, dynamic> json) {
    return AddonSourceConfig(
      id: json['id'] as String,
      name: json['name'] as String,
      url: json['url'] as String,
      manifestUrl: json['manifestUrl'] as String? ?? json['url'] as String,
      version: json['version'] as String? ?? '1.0.0',
      isDefault: json['isDefault'] as bool? ?? false,
      isEnabled: json['isEnabled'] as bool? ?? true,
      status: AddonConnectionStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => AddonConnectionStatus.connected,
      ),
      statusMessage: json['statusMessage'] as String? ?? 'Operational',
      lastRefreshed: json['lastRefreshed'] != null
          ? DateTime.tryParse(json['lastRefreshed'] as String)
          : null,
      resources: (json['resources'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
          ['search', 'stream'],
      qualityTiers: (json['qualityTiers'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
          ['Hi-Res (24-bit)', 'Lossless (16-bit)'],
      requiresAuth: json['requiresAuth'] as bool? ?? false,
      authRealm: json['authRealm'] as String?,
      bitchordAuth: json['bitchordAuth'] as bool? ?? false,
      allowDownloads: json['allowDownloads'] as bool? ?? true,
      checkValidLossless: json['checkValidLossless'] as bool? ?? true,
      upstreamProvider: json['upstreamProvider'] as String?,
      metadata: json['metadata'] as Map<String, dynamic>? ?? {},
    );
  }
}
