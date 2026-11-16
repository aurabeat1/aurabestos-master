// Copyright (C) 2026 AuraBeat Project.
// Unified Audio Engine Architecture uniting portable DSP, Output Negotiation,
// PCM boundary layer, Equalizer curves, and format capability modeling.

import 'dsp/audio_processor.dart';
import 'dsp/biquad_equalizer.dart';
import 'dsp/equalizer_curve.dart';
import 'dsp/equalizer_preset.dart';
import 'dsp/silence_skipper.dart';
import 'dsp/sola_time_stretch.dart';
import 'dsp/stereo_widener.dart';
import 'negotiator/output_negotiator.dart';
import 'pcm/audio_block.dart';
import '../audio_bridge.dart';

export 'pcm/pcm_encoding.dart';
export 'pcm/audio_block.dart';
export 'pcm/pcm_boundary.dart';
export 'dsp/audio_processor.dart';
export 'dsp/equalizer_curve.dart';
export 'dsp/equalizer_preset.dart';
export 'dsp/biquad_equalizer.dart';
export 'dsp/sola_time_stretch.dart';
export 'dsp/sinc_rate_converter.dart';
export 'dsp/silence_skipper.dart';
export 'dsp/stereo_widener.dart';
export 'pipeline/audio_pipeline_telemetry.dart';
export 'buffer/decode_ahead_buffer.dart';
export 'negotiator/output_negotiator.dart';
export 'dsd/dsd_format.dart';

/// Master Audio Engine facade for AuraBeat.
class AuraBeatAudioEngine {
  static final AuraBeatAudioEngine instance = AuraBeatAudioEngine._internal();

  final DspChain dspChain = DspChain();
  late final BiquadEqualizer biquadEqualizer;
  late final StereoWidener stereoWidener;
  late final SilenceSkipper silenceSkipper;
  late final SolaTimeStretch solaTimeStretch;

  late EqCurve _activeEqCurve;
  late EqualizerPreset _activePreset;
  OutputNegotiationResult? _lastNegotiationResult;

  AuraBeatAudioEngine._internal() {
    _activeEqCurve = EqCurve.flat;
    _activePreset = EqualizerPreset.flat;

    stereoWidener = DesktopSpatialAudio();
    biquadEqualizer = BiquadEqualizer();
    silenceSkipper = SilenceSkipper();
    solaTimeStretch = SolaTimeStretch();

    // In BitChord Desktop 1.8 (DesktopAudioEngine.kt:blend), spatial widening runs FIRST,
    // followed by the equalizer, ensuring linear mid/side imaging before frequency shaping.
    dspChain.add(stereoWidener);
    dspChain.add(biquadEqualizer);
    dspChain.add(silenceSkipper);
  }

  EqCurve get activeEqCurve => _activeEqCurve;
  EqualizerPreset get activePreset => _activePreset;
  OutputNegotiationResult? get lastNegotiationResult => _lastNegotiationResult;

  /// Applies an equalizer preset and syncs with the underlying platform audio engine.
  void applyPreset(EqualizerPreset preset) {
    if (preset == EqualizerPreset.custom) return;
    _activePreset = preset;
    _activeEqCurve = manualCurve(preset.bandsDb);
    biquadEqualizer.setTuning(curve: _activeEqCurve);
    _syncEqualizerToPlatform();
  }

  /// Sets custom manual 7-band slider values and recalculates anti-clipping preamp attenuation.
  void setManualBands(List<double> bandsDb) {
    _activeEqCurve = manualCurve(bandsDb);
    _activePreset = EqualizerPreset.matching(bandsDb);
    biquadEqualizer.setTuning(curve: _activeEqCurve);
    _syncEqualizerToPlatform();
  }

  /// Sets tone pad coordinate with warm/bright tilt and scoop/push contour.
  void setTonePad(int x, int y, {bool focused = false}) {
    _activeEqCurve = toneCurve(x, y, focused: focused);
    _activePreset = EqualizerPreset.custom;
    biquadEqualizer.setTuning(curve: _activeEqCurve);
    _syncEqualizerToPlatform();
  }

  /// Sets stereo balance trim (-1.0 to +1.0).
  void setBalance(double balance) {
    biquadEqualizer.setBalance(balance);
  }

  /// Sets Desktop Spatial Audio state (matching BitChord Desktop: playbackEngine.setSpatialAudio).
  void setSpatialAudio(bool enabled) {
    stereoWidener.isEnabled = enabled;
    WebAudioBridge.setSpatialAudio(enabled);
  }

  /// Backward-compatible alias for setSpatialAudio.
  void setStereoWidening(bool enabled) {
    setSpatialAudio(enabled);
  }

  /// Sets playback speed using pitch-preserving SOLA time stretching (0.25x - 3.0x).
  void setPlaybackSpeed(double speed) {
    solaTimeStretch.speed = speed;
    WebAudioBridge.setPlaybackSpeed(speed);
  }

  /// Enables or disables dynamic silence skipping.
  void setSilenceSkipping(bool enabled) {
    silenceSkipper.isEnabled = enabled;
    WebAudioBridge.setSilenceSkipping(enabled);
  }

  /// Processes an audio block through the complete inline DSP chain and time-stretcher.
  void processBlock(AudioBlock block) {
    dspChain.process(block);
    solaTimeStretch.processBlock(block);
  }

  /// Resets all internal DSP states, histories, and filters.
  void reset() {
    dspChain.reset();
    solaTimeStretch.reset();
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
