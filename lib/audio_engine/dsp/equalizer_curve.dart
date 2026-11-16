// Copyright (C) 2026 AuraBeat Project.
// Adapted from BitChord audio engine (Apache License 2.0).

import 'dart:math' as math;

/// The shape of one filter slot in [EqLayout].
enum FilterKind {
  bell,
  lowShelf,
  highShelf,
}

/// A filter slot's fixed identity: its shape and where on the frequency spectrum it sits.
class FilterSlot {
  final FilterKind kind;
  final double frequencyHz;

  const FilterSlot(this.kind, this.frequencyHz);
}

/// Fixed 10-slot filter cascade layout uniting 7-band manual sliders and a 2-axis tone pad.
///
/// Running all 10 slots continuously (holding unused slots at 0 dB) guarantees that
/// switching presets or tabs is a smooth gain change that glides silently without
/// tearing filter state mid-signal.
class EqLayout {
  /// The seven center frequencies for the manual slider tab.
  static const List<double> manualBandsHz = [
    60.0,
    150.0,
    400.0,
    1000.0,
    2500.0,
    6000.0,
    14000.0,
  ];

  /// Q factor for manual bands: wide enough (~1.3 octaves) to overlap smoothly.
  static const double manualQ = 1.0;

  static const int manualFirst = 0;
  static const int manualCount = 7;

  /// Slots 7..9: the tone pad's tilt pair and mid contour.
  static const int toneLow = 7;
  static const int toneMid = 8;
  static const int toneHigh = 9;

  static const int totalSlots = 10;

  /// The complete 10-slot cascade specification.
  static final List<FilterSlot> slots = [
    const FilterSlot(FilterKind.lowShelf, 60.0),
    const FilterSlot(FilterKind.bell, 150.0),
    const FilterSlot(FilterKind.bell, 400.0),
    const FilterSlot(FilterKind.bell, 1000.0),
    const FilterSlot(FilterKind.bell, 2500.0),
    const FilterSlot(FilterKind.bell, 6000.0),
    const FilterSlot(FilterKind.highShelf, 14000.0),
    const FilterSlot(FilterKind.lowShelf, 250.0),
    const FilterSlot(FilterKind.bell, 1000.0),
    const FilterSlot(FilterKind.highShelf, 4000.0),
  ];

  /// Slider range: ±12 dB.
  static const double manualRangeDb = 12.0;

  /// Tone pad steps on each axis.
  static const int toneSteps = 5;

  /// Decibels per step of the tone pad (±6 dB max at corners).
  static const double toneDbPerStep = 1.2;

  /// Corner frequencies for the tone pad's tilt pair.
  static const List<double> toneTiltHz = [250.0, 4000.0];
}

/// A rendered equalizer curve containing gains, Qs, and anti-clipping makeup attenuation.
class EqCurve {
  final List<double> gainsDb;
  final List<double> qs;

  /// Make-up attenuation, always at or below zero.
  ///
  /// Boosting any band raises the peak of the signal. Because standard digital PCM
  /// has no headroom above full scale (0 dBFS), the whole curve is pulled down by
  /// however much its loudest point was pushed up, preventing digital clipping.
  final double preampDb;

  const EqCurve({
    required this.gainsDb,
    required this.qs,
    required this.preampDb,
  });

  static final EqCurve flat = EqCurve.of(
    List.filled(EqLayout.totalSlots, 0.0),
    List.filled(EqLayout.totalSlots, 0.707),
  );

  /// Builds a curve and calculates the exact anti-clipping preamp attenuation required.
  factory EqCurve.of(List<double> gainsDb, List<double> qs) {
    return EqCurve(
      gainsDb: List.unmodifiable(gainsDb),
      qs: List.unmodifiable(qs),
      preampDb: preampFor(gainsDb, qs),
    );
  }

  /// Calculates the combined frequency response of this curve at [hz] in decibels (including preamp).
  double responseAtHz(double hz) {
    double sum = preampDb;
    for (int i = 0; i < EqLayout.totalSlots; i++) {
      sum += sectionGainDb(EqLayout.slots[i], gainsDb[i], qs[i], hz);
    }
    return sum;
  }
}

/// Constructs an [EqCurve] from the 7 manual slider values. Unused tone slots stay flat.
EqCurve manualCurve(List<double> bandsDb) {
  final gains = List.filled(EqLayout.totalSlots, 0.0);
  final qs = List.filled(EqLayout.totalSlots, 0.707);

  for (int band = 0; band < EqLayout.manualCount; band++) {
    final val = band < bandsDb.length ? bandsDb[band] : 0.0;
    gains[EqLayout.manualFirst + band] = val.clamp(-EqLayout.manualRangeDb, EqLayout.manualRangeDb);
    qs[EqLayout.manualFirst + band] = EqLayout.manualQ;
  }

  return EqCurve.of(gains, qs);
}

/// Constructs an [EqCurve] from a 2-axis tone pad coordinate.
///
/// [x] tilts: negative is warm (low shelf up, high shelf down), positive is bright.
/// [y] is contour: negative scoops mids, positive pushes mids forward.
/// [focused] adjusts Q (bandwidth) between wide/rich and narrow/focused.
EqCurve toneCurve(int x, int y, {bool focused = false}) {
  final gains = List.filled(EqLayout.totalSlots, 0.0);
  final qs = List.filled(EqLayout.totalSlots, 0.707);

  final steps = EqLayout.toneSteps;
  final tilt = x.clamp(-steps, steps) * EqLayout.toneDbPerStep;
  final contour = y.clamp(-steps, steps) * EqLayout.toneDbPerStep;

  gains[EqLayout.toneLow] = -tilt;
  gains[EqLayout.toneHigh] = tilt;
  gains[EqLayout.toneMid] = contour;

  final shelfQ = focused ? 0.9 : 0.5;
  final bellQ = focused ? 2.2 : 0.7;

  qs[EqLayout.toneLow] = shelfQ;
  qs[EqLayout.toneHigh] = shelfQ;
  qs[EqLayout.toneMid] = bellQ;

  return EqCurve.of(gains, qs);
}

const int _responsePoints = 96;

/// Calculates how far down the curve must be pulled to stop digital clipping.
///
/// Sweeps the summed magnitude across 96 log-spaced frequencies from 20 Hz to 20 kHz.
double preampFor(List<double> gainsDb, List<double> qs) {
  double peak = 0.0;
  for (int point = 0; point < _responsePoints; point++) {
    final hz = _responseFrequency(point);
    double sum = 0.0;
    for (int slot = 0; slot < EqLayout.totalSlots; slot++) {
      sum += sectionGainDb(EqLayout.slots[slot], gainsDb[slot], qs[slot], hz);
    }
    if (sum > peak) {
      peak = sum;
    }
  }
  return -peak;
}

/// Log-spaced points across the audible band: 20 Hz to 20 kHz.
double _responseFrequency(int point) {
  final fraction = point / (_responsePoints - 1);
  return 20.0 * math.pow(1000.0, fraction);
}

/// One section's analog prototype biquad magnitude contribution at [hz], in decibels.
double sectionGainDb(FilterSlot slot, double gainDb, double q, double hz) {
  if (gainDb.abs() < 0.01) return 0.0;

  final a = math.pow(10.0, gainDb / 40.0);
  final a2 = a * a;
  final x = hz / slot.frequencyHz;
  final x2 = x * x;
  final qq = q * q;

  double magnitude;
  switch (slot.kind) {
    case FilterKind.bell:
      final flat = (1 - x2) * (1 - x2);
      magnitude = math.sqrt((flat + x2 * a2 / qq) / (flat + x2 / (a2 * qq)));
      break;

    case FilterKind.lowShelf:
      final common = x2 * a / qq;
      magnitude = a * math.sqrt(((a - x2) * (a - x2) + common) / ((1 - a * x2) * (1 - a * x2) + common));
      break;

    case FilterKind.highShelf:
      final common = x2 * a / qq;
      magnitude = a * math.sqrt(((1 - a * x2) * (1 - a * x2) + common) / ((a - x2) * (a - x2) + common));
      break;
  }

  return 20.0 * (math.log(magnitude) / math.ln10);
}
