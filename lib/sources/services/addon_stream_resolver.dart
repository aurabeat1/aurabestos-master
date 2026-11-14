import '../addon_source_registry.dart';
import '../adapters/bitchord_protocol_adapter.dart';
import '../models/audio_quality_models.dart';
import 'addon_quality_manager.dart';

/// Stream Resolver with Intelligent Provider Fallback
/// Attempts to resolve genuine lossless/Hi-Res streams from enabled add-ons.
/// If a provider returns 401, 404, 429, or times out, seamlessly falls through
/// to the next available provider.
class AddonStreamResolver {
  static final AddonStreamResolver instance = AddonStreamResolver._internal();

  AddonStreamResolver._internal();

  /// Resolves an audio stream for a track, querying enabled sources in priority order.
  Future<ResolvedStream?> resolveTrackStream({
    required String trackId,
    required String title,
    required String artist,
    GlobalQualityProfile? qualityProfile,
    bool isWifi = true,
  }) async {
    final registry = AddonSourceRegistry.instance;
    final enabledSources = registry.enabledSources;
    if (enabledSources.isEmpty) return null;

    final targetProfile = qualityProfile ?? AddonQualityManager.instance.preferences.streamingQuality;

    for (final source in enabledSources) {
      final negotiatedQuality = AddonQualityManager.instance.mapQuality(
        requested: targetProfile,
        supportedOptions: source.qualityTiers,
        isWifi: isWifi,
      );

      final atmosParam = AddonQualityManager.instance.negotiateAtmos(
        atmosSupported: source.resources.contains('atmos') || source.qualityTiers.any((q) => q.toLowerCase().contains('atmos')),
      );

      final adapter = BitChordProtocolAdapter(source);
      try {
        final stream = await adapter.resolveStream(
          trackId: trackId,
          quality: negotiatedQuality,
          atmos: atmosParam,
        );

        if (stream != null) {
          // Check strict lossless preference
          if (AddonQualityManager.instance.preferences.strictLossless && !stream.metadata.isLossless) {
            // User requested strict lossless, continue looking for lossless source
            continue;
          }
          return stream;
        }
      } catch (_) {
        // Fallback to next source
        continue;
      }
    }

    return null;
  }
}
