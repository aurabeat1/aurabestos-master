// Copyright (C) 2026 AuraBeat Project.
// Adapted from BitChord audio engine (Apache License 2.0).

/// Pre-configured equalizer presets tuned for the 7 manual bands:
/// 60Hz (low shelf), 150Hz, 400Hz, 1kHz, 2.5kHz, 6kHz, and 14kHz (high shelf).
enum EqualizerPreset {
  flat(
    displayName: 'Flat',
    bandsDb: [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
  ),
  acoustic(
    displayName: 'Acoustic',
    bandsDb: [3.0, 1.5, 0.0, 1.5, 2.5, 2.0, 1.0],
  ),
  bassBoost(
    displayName: 'Bass Boost',
    bandsDb: [6.0, 4.0, 1.5, 0.0, 0.0, 0.0, 0.0],
  ),
  bassCut(
    displayName: 'Bass Cut',
    bandsDb: [-6.0, -4.0, -1.5, 0.0, 0.0, 0.0, 0.0],
  ),
  vocal(
    displayName: 'Vocal',
    bandsDb: [-3.0, -1.5, 1.0, 3.5, 3.0, 1.0, -1.0],
  ),
  trebleBoost(
    displayName: 'Treble Boost',
    bandsDb: [0.0, 0.0, 0.0, 0.0, 1.5, 3.5, 5.0],
  ),
  trebleCut(
    displayName: 'Treble Cut',
    bandsDb: [0.0, 0.0, 0.0, 0.0, -1.5, -3.5, -5.0],
  ),
  loudness(
    displayName: 'Loudness',
    bandsDb: [6.0, 3.5, 0.0, -1.5, -1.0, 2.0, 5.0],
  ),
  spokenWord(
    displayName: 'Spoken Word',
    bandsDb: [-5.0, -2.5, 1.5, 4.0, 3.5, 1.5, -2.0],
  ),
  electronic(
    displayName: 'Electronic',
    bandsDb: [5.0, 3.0, -1.0, 0.0, 1.0, 3.0, 4.0],
  ),
  rock(
    displayName: 'Rock',
    bandsDb: [4.0, 2.5, -1.0, -1.5, 1.0, 3.0, 3.5],
  ),
  hipHop(
    displayName: 'Hip-Hop',
    bandsDb: [6.0, 4.0, 0.5, -1.0, 0.5, 2.0, 2.5],
  ),
  jazz(
    displayName: 'Jazz',
    bandsDb: [3.0, 1.5, 0.0, 1.0, 1.5, 2.0, 2.5],
  ),
  classical(
    displayName: 'Classical',
    bandsDb: [3.0, 2.0, 0.0, 0.0, 1.0, 2.5, 3.0],
  ),
  smallSpeakers(
    displayName: 'Small Speakers',
    bandsDb: [5.0, 4.0, 2.0, 0.5, 0.0, -1.0, -2.0],
  ),
  lateNight(
    displayName: 'Late Night',
    bandsDb: [3.0, 1.0, 0.0, 1.5, 1.0, -1.0, -3.0],
  ),
  custom(
    displayName: 'Custom',
    bandsDb: [],
  );

  final String displayName;
  final List<double> bandsDb;

  const EqualizerPreset({
    required this.displayName,
    required this.bandsDb,
  });

  /// Identifies the preset whose curve matches [bands], or [EqualizerPreset.custom] if custom.
  static EqualizerPreset matching(List<double> bands) {
    if (bands.length != 7) return EqualizerPreset.custom;
    for (final preset in EqualizerPreset.values) {
      if (preset == EqualizerPreset.custom) continue;
      bool matches = true;
      for (int i = 0; i < 7; i++) {
        if ((preset.bandsDb[i] - bands[i]).abs() >= 0.05) {
          matches = false;
          break;
        }
      }
      if (matches) return preset;
    }
    return EqualizerPreset.custom;
  }
}
