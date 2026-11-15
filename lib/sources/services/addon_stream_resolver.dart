import '../addon_source_registry.dart';
import '../adapters/bitchord_protocol_adapter.dart';
import '../models/audio_quality_models.dart';
import 'addon_quality_manager.dart';
import 'lossless_output_manager.dart';

/// Stream Resolver with Intelligent Provider Fallback
/// Attempts to resolve genuine lossless/Hi-Res streams from enabled add-ons.
/// Respects BitChord download permissions (allowDownloads: 0) and
/// lossless output gates (checkValidLossless: 1).
/// If a provider returns 401, 404, 429, or times out, seamlessly falls through
/// to the next available provider in prioritized sortOrder.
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
    bool isDownload = false,
  }) async {
    final registry = AddonSourceRegistry.instance;
    final enabledSources = registry.enabledSources;
    if (enabledSources.isEmpty) return null;

    final targetProfile = qualityProfile ?? AddonQualityManager.instance.preferences.streamingQuality;
    final outputManager = LosslessOutputManager.instance;

    for (final source in enabledSources) {
      // BitChord allowDownloads check: if downloading and source does not allow downloads, skip
      if (isDownload && !source.allowDownloads) {
        continue;
      }

      // BitChord checkValidLossless gate check
      if (!outputManager.shouldAllowGatedSource(source)) {
        continue;
      }

      final negotiatedQuality = source.selectedQualityOption ??
          AddonQualityManager.instance.mapQuality(
            requested: targetProfile,
            supportedOptions: source.qualityTiers,
            isWifi: isWifi,
          );

      final atmosParam = AddonQualityManager.instance.negotiateAtmos(
        atmosSupported: source.resources.contains('atmos') ||
            source.qualityTiers.any((q) => q.toLowerCase().contains('atmos')),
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
        // Fallback to next source in priority order
        continue;
      }
    }

    return null;
  }
}
