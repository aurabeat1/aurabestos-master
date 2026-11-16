// Copyright (C) 2026 AuraBeat Project.
// Adapted from BitChord Desktop audio engine (10-Slot Cytomic State-Variable Filter Equalizer).

import 'dart:math' as math;
import 'dart:typed_data';
import '../pcm/audio_block.dart';
import 'audio_processor.dart';
import 'equalizer_curve.dart';

/// 10-slot biquad / Cytomic state-variable filter (SVF) equalizer.
///
/// Combines 7 manual band sliders (slots 0..6) with a 2-axis tone pad (slots 7..9)
/// into a single continuous filter cascade with trapezoidal integration, anti-clipping
/// make-up attenuation, stereo balance trim, and zipper-free sub-block parameter gliding.
class BiquadEqualizer implements FloatAudioProcessor {
  static const int glideFrames = 64;
  static const double glideRate = 0.08;
  static const double settledDb = 0.01;
  static const double settledBalance = 0.0005;
  static const double minQ = 0.05;
  static const double minHz = 10.0;
  static const double maxFrequencyFraction = 0.45;
  static const double denormalFloor = 1e-12;

  final int channelCount;
  final int sampleRate;

  @override
  String get name => 'BiquadEqualizer';

  @override
  bool isEnabled = true;

  EqCurve _targetCurve = EqCurve.flat;
  double _targetBalance = 0.0;

  final Float64List _currentGainDb = Float64List(EqLayout.totalSlots);
  final Float64List _currentQ = Float64List(EqLayout.totalSlots);
  double _currentPreampDb = 0.0;
  double _currentBalance = 0.0;

  final Float64List _coeffA1 = Float64List(EqLayout.totalSlots);
  final Float64List _coeffA2 = Float64List(EqLayout.totalSlots);
  final Float64List _coeffA3 = Float64List(EqLayout.totalSlots);
  final Float64List _mixInput = Float64List(EqLayout.totalSlots);
  final Float64List _mixBand = Float64List(EqLayout.totalSlots);
  final Float64List _mixLow = Float64List(EqLayout.totalSlots);

  final Int32List _activeSlots = Int32List(EqLayout.totalSlots);
  final List<bool> _running = List.filled(EqLayout.totalSlots, false);

  late Float64List _state;
  late Float64List _channelGain;

  BiquadEqualizer({
    this.channelCount = 2,
    this.sampleRate = 44100,
  }) {
    assert(channelCount > 0, 'channelCount must be positive');
    assert(sampleRate > 0, 'sampleRate must be positive');

    _state = Float64List(channelCount * EqLayout.totalSlots * 2);
    _channelGain = Float64List(channelCount);
    _channelGain.fillRange(0, channelCount, 1.0);

    for (int i = 0; i < EqLayout.totalSlots; i++) {
      _currentQ[i] = 0.707;
    }
    _snapToTarget();
  }

  /// Sets target tuning curve and stereo balance [-1.0 .. +1.0].
  void setTuning({required EqCurve curve, double balance = 0.0}) {
    _targetCurve = curve;
    _targetBalance = balance.clamp(-1.0, 1.0);
  }

  /// Sets manual 7-band slider gains in decibels.
  void setManualBands(List<double> bandsDb) {
    setTuning(curve: manualCurve(bandsDb), balance: _targetBalance);
  }

  /// Sets 2-axis tone pad coordinate.
  void setTonePad(int x, int y, {bool focused = false}) {
    setTuning(curve: toneCurve(x, y, focused: focused), balance: _targetBalance);
  }

  /// Sets stereo balance trim.
  void setBalance(double balance) {
    _targetBalance = balance.clamp(-1.0, 1.0);
  }

  @override
  void reset() {
    _state.fillRange(0, _state.length, 0.0);
    _running.fillRange(0, _running.length, false);
    _snapToTarget();
  }

  @override
  void process(AudioBlock block) {
    if (!isEnabled || block.sampleCount == 0) return;
    if (_isFlat() && _isSettled()) return;

    final samples = block.samples;
    final count = block.sampleCount;
    int index = 0;

    while (index < count) {
      final remaining = count - index;
      final subBlock = math.min(remaining, glideFrames * channelCount);

      _glideTowards();
      final active = _prepareSections();
      _prepareChannelGains();

      int at = index;
      final end = index + subBlock;

      while (at < end) {
        for (int ch = 0; ch < channelCount; ch++) {
          if (at >= end) break;
          double s = samples[at];
          for (int slotIdx = 0; slotIdx < active; slotIdx++) {
            s = _section(_activeSlots[slotIdx], ch, s);
          }
          samples[at] = s * _channelGain[ch];
          at++;
        }
      }

      _flushDenormals(active);
      index = end;
    }
  }

  double _section(int slot, int channel, double input) {
    final i = (channel * EqLayout.totalSlots + slot) * 2;
    final ic1 = _state[i];
    final ic2 = _state[i + 1];
    final v3 = input - ic2;
    final v1 = _coeffA1[slot] * ic1 + _coeffA2[slot] * v3;
    final v2 = ic2 + _coeffA2[slot] * ic1 + _coeffA3[slot] * v3;
    _state[i] = 2.0 * v1 - ic1;
    _state[i + 1] = 2.0 * v2 - ic2;
    return _mixInput[slot] * input + _mixBand[slot] * v1 + _mixLow[slot] * v2;
  }

  void _snapToTarget() {
    for (int i = 0; i < EqLayout.totalSlots; i++) {
      _currentGainDb[i] = _targetCurve.gainsDb[i];
      _currentQ[i] = _targetCurve.qs[i];
    }
    _currentPreampDb = _targetCurve.preampDb;
    _currentBalance = _targetBalance;
  }

  void _glideTowards() {
    for (int slot = 0; slot < EqLayout.totalSlots; slot++) {
      _currentGainDb[slot] = _linearGlide(_currentGainDb[slot], _targetCurve.gainsDb[slot]);
      _currentQ[slot] = _geometricGlide(_currentQ[slot], _targetCurve.qs[slot]);
    }
    _currentPreampDb = _linearGlide(_currentPreampDb, _targetCurve.preampDb);
    _currentBalance = _linearGlide(_currentBalance, _targetBalance);
  }

  double _linearGlide(double current, double target) {
    return current + (target - current) * glideRate;
  }

  double _geometricGlide(double current, double target) {
    final from = math.log(math.max(minQ, current));
    final to = math.log(math.max(minQ, target));
    return math.exp(from + (to - from) * glideRate);
  }

  bool _isFlat() {
    if (_targetBalance.abs() >= settledBalance) return false;
    if (_targetCurve.preampDb.abs() >= settledDb) return false;
    for (int i = 0; i < EqLayout.totalSlots; i++) {
      if (_targetCurve.gainsDb[i].abs() >= settledDb) return false;
    }
    return true;
  }

  bool _isSettled() {
    if ((_currentBalance - _targetBalance).abs() >= settledBalance) return false;
    if ((_currentPreampDb - _targetCurve.preampDb).abs() >= settledDb) return false;
    for (int i = 0; i < EqLayout.totalSlots; i++) {
      if ((_currentGainDb[i] - _targetCurve.gainsDb[i]).abs() >= settledDb) return false;
    }
    return true;
  }

  int _prepareSections() {
    int active = 0;
    for (int slot = 0; slot < EqLayout.totalSlots; slot++) {
      if (_currentGainDb[slot].abs() >= settledDb) {
        _updateCoefficients(slot);
        _activeSlots[active++] = slot;
        _running[slot] = true;
      } else if (_running[slot]) {
        _clearState(slot);
        _running[slot] = false;
      }
    }
    return active;
  }

  void _updateCoefficients(int slot) {
    final spec = EqLayout.slots[slot];
    final double a = math.pow(10.0, _currentGainDb[slot] / 40.0).toDouble();
    final q = math.max(minQ, _currentQ[slot]);
    final base = math.tan(math.pi * _usableFrequency(spec.frequencyHz) / sampleRate);

    double g;
    double k;
    switch (spec.kind) {
      case FilterKind.bell:
        g = base;
        k = 1.0 / (q * a);
        _mixInput[slot] = 1.0;
        _mixBand[slot] = k * (a * a - 1.0);
        _mixLow[slot] = 0.0;
        break;

      case FilterKind.lowShelf:
        g = base / math.sqrt(a);
        k = 1.0 / q;
        _mixInput[slot] = 1.0;
        _mixBand[slot] = k * (a - 1.0);
        _mixLow[slot] = a * a - 1.0;
        break;

      case FilterKind.highShelf:
        g = base * math.sqrt(a);
        k = 1.0 / q;
        _mixInput[slot] = a * a;
        _mixBand[slot] = k * (1.0 - a) * a;
        _mixLow[slot] = 1.0 - a * a;
        break;
    }

    final d = 1.0 / (1.0 + g * (g + k));
    _coeffA1[slot] = d;
    _coeffA2[slot] = g * d;
    _coeffA3[slot] = g * (g * d);
  }

  double _usableFrequency(double hz) {
    return hz.clamp(minHz, sampleRate * maxFrequencyFraction);
  }

  void _prepareChannelGains() {
    final preamp = math.pow(10.0, _currentPreampDb / 20.0).toDouble();
    if (channelCount == 2) {
      _channelGain[0] = preamp * math.min(1.0, 1.0 - _currentBalance);
      _channelGain[1] = preamp * math.min(1.0, 1.0 + _currentBalance);
    } else {
      _channelGain.fillRange(0, channelCount, preamp);
    }
  }

  void _clearState(int slot) {
    for (int ch = 0; ch < channelCount; ch++) {
      final i = (ch * EqLayout.totalSlots + slot) * 2;
      _state[i] = 0.0;
      _state[i + 1] = 0.0;
    }
  }

  void _flushDenormals(int active) {
    for (int index = 0; index < active; index++) {
      final slot = _activeSlots[index];
      for (int ch = 0; ch < channelCount; ch++) {
        final i = (ch * EqLayout.totalSlots + slot) * 2;
        if (_state[i].abs() < denormalFloor) _state[i] = 0.0;
        if (_state[i + 1].abs() < denormalFloor) _state[i + 1] = 0.0;
      }
    }
  }
}
