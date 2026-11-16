// Copyright (C) 2026 AuraBeat Project.
// Unified Audio Engine Architecture uniting portable DSP, Output Negotiation,
// PCM boundary layer, Equalizer curves, and format capability modeling.

import 'dsp/equalizer_curve.dart';
import 'dsp/equalizer_preset.dart';
import 'negotiator/output_negotiator.dart';
import '../audio_bridge.dart';

export 'pcm/pcm_encoding.dart';
export 'pcm/audio_block.dart';
export 'pcm/pcm_boundary.dart';
export 'dsp/audio_processor.dart';
export 'dsp/equalizer_curve.dart';
export 'dsp/equalizer_preset.dart';
export 'negotiator/output_negotiator.dart';
export 'dsd/dsd_format.dart';

/// Master Audio Engine facade for AuraBeat.
class AuraBeatAudioEngine {
  static final AuraBeatAudioEngine instance = AuraBeatAudioEngine._internal();

  AuraBeatAudioEngine._internal() {
    _activeEqCurve = EqCurve.flat;
    _activePreset = EqualizerPreset.flat;
  }

  late EqCurve _activeEqCurve;
  late EqualizerPreset _activePreset;
  OutputNegotiationResult? _lastNegotiationResult;

  EqCurve get activeEqCurve => _activeEqCurve;
  EqualizerPreset get activePreset => _activePreset;
  OutputNegotiationResult? get lastNegotiationResult => _lastNegotiationResult;

  /// Applies an equalizer preset and syncs with the underlying platform audio engine.
  void applyPreset(EqualizerPreset preset) {
    if (preset == EqualizerPreset.custom) return;
    _activePreset = preset;
    _activeEqCurve = manualCurve(preset.bandsDb);
    _syncEqualizerToPlatform();
  }

  /// Sets custom manual 7-band slider values and recalculates anti-clipping preamp attenuation.
  void setManualBands(List<double> bandsDb) {
    _activeEqCurve = manualCurve(bandsDb);
    _activePreset = EqualizerPreset.matching(bandsDb);
    _syncEqualizerToPlatform();
  }

  /// Sets tone pad coordinate with warm/bright tilt and scoop/push contour.
  void setTonePad(int x, int y, {bool focused = false}) {
    _activeEqCurve = toneCurve(x, y, focused: focused);
    _activePreset = EqualizerPreset.custom;
    _syncEqualizerToPlatform();
  }

  /// Negotiates audio pipeline output for a track and hardware route.
  OutputNegotiationResult negotiate({
    required SourceDescriptor source,
    required RouteDescriptor route,
    String decoderName = 'AuraBeat CoreAudio / AVPlayer',
  }) {
    final result = OutputNegotiator.negotiate(
      source: source,
      route: route,
      decoderName: decoderName,
      isEqActive: _activePreset != EqualizerPreset.flat,
      preampDb: _activeEqCurve.preampDb,
    );
    _lastNegotiationResult = result;
    return result;
  }

  void _syncEqualizerToPlatform() {
    // Sync 7 slider gains to platform audio bridge
    final bands = <double>[];
    for (int i = 0; i < EqLayout.manualCount; i++) {
      bands.add(_activeEqCurve.gainsDb[EqLayout.manualFirst + i]);
    }
    WebAudioBridge.setEqualizer(bands);
  }
}
