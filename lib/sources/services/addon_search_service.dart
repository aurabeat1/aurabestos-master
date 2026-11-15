import 'dart:async';
import '../addon_source_registry.dart';
import '../adapters/bitchord_protocol_adapter.dart';
import '../models/audio_quality_models.dart';
import 'addon_quality_manager.dart';
import 'lossless_output_manager.dart';

/// Centralized Multi-Source Search Aggregator
/// Queries all enabled add-on sources in prioritized order,
/// filters out gated sources when output does not qualify,
/// normalizes track rows, deduplicates tracks, and preserves verified source attribution.
class AddonSearchService {
  static final AddonSearchService instance = AddonSearchService._internal();

  AddonSearchService._internal();

  /// Searches enabled add-on sources in parallel.
  Future<List<Map<String, dynamic>>> searchAllSources({
    required String query,
    GlobalQualityProfile? qualityProfile,
    int limitPerSource = 15,
  }) async {
    final registry = AddonSourceRegistry.instance;
    final enabledSources = registry.enabledSources;
    if (enabledSources.isEmpty || query.trim().isEmpty) return [];

    final profile = qualityProfile ?? AddonQualityManager.instance.preferences.streamingQuality;
    final outputManager = LosslessOutputManager.instance;

    // Filter out sources that are gated by checkValidLossless when audio route is not qualified
    final qualifyingSources = enabledSources.where((source) {
      return outputManager.shouldAllowGatedSource(source);
    }).toList();

    if (qualifyingSources.isEmpty) return [];

    final searchFutures = qualifyingSources.map((source) async {
      final quality = source.selectedQualityOption ??
          AddonQualityManager.instance.mapQuality(
            requested: profile,
            supportedOptions: source.qualityTiers,
          );

      final atmos = AddonQualityManager.instance.negotiateAtmos(
        atmosSupported: source.resources.contains('atmos') ||
            source.qualityTiers.any((q) => q.toLowerCase().contains('atmos')),
      );

      final adapter = BitChordProtocolAdapter(source);
      try {
        return await adapter.search(
          query: query,
          quality: quality,
          atmos: atmos,
          limit: limitPerSource,
        );
      } catch (_) {
        return <Map<String, dynamic>>[];
      }
    });

    final resultsBySource = await Future.wait(searchFutures);
    final allTracks = <Map<String, dynamic>>[];
    final seenKeys = <String>{};

    for (final tracks in resultsBySource) {
      for (final t in tracks) {
        final title = (t['title'] ?? '').toString().trim().toLowerCase();
        final artist = (t['artist'] ?? '').toString().trim().toLowerCase();
        final key = '$title::$artist';

        if (title.isNotEmpty && !seenKeys.contains(key)) {
          seenKeys.add(key);
          allTracks.add(t);
        }
      }
    }

    return allTracks;
  }
}
