// Copyright (C) 2026 AuraBeat Project.
// Adapted from BitChord Desktop audio engine (Dynamic Silence Skipping DSP).

import 'dart:math' as math;
import 'dart:typed_data';
import '../pcm/audio_block.dart';
import 'audio_processor.dart';

/// Dynamic silence skipper cutting long silent gaps while preserving natural fade tails.
///
/// Implements an intelligent audio gating state machine:
/// - Detects silence below threshold (-30 dBFS / 1024 on 16-bit scale).
/// - Drops continuous silent segments exceeding 1.0 second.
/// - Retains 100ms fade tails at 10% volume to prevent abrupt cuts and clicks.
/// - Accurately logs [skippedFrames] for playhead position synchronization.
class SilenceSkipper implements AudioProcessor {
  static const int minSilenceUs = 1000000; // 1 second
  static const int keptEachEndUs = 100000; // 100 ms
  static const double threshold = 1024.0 / 32768.0; // ~0.03125
  static const double keptVolume = 0.1;

  final int channels;
  final int sampleRate;

  @override
  String get name => 'SilenceSkipper';

  @override
  bool isEnabled = false;

  late final int minSilenceFrames;
  late final int keptFrames;

  late Float32List _pending;
  int _pendingFrames = 0;

  late Float32List _tail;
  int _tailFrames = 0;
  int _tailWrite = 0;

  bool _skipping = false;
  Float32List _output = Float32List(0);
  int _outputCount = 0;
  int _skippedFrames = 0;

  SilenceSkipper({
    this.channels = 2,
    this.sampleRate = 44100,
  }) {
    assert(channels > 0, 'channels must be positive');
    assert(sampleRate > 0, 'sampleRate must be positive');

    minSilenceFrames = (sampleRate * minSilenceUs / 1000000).toInt();
    keptFrames = math.max(1, (sampleRate * keptEachEndUs / 1000000).toInt());

    _pending = Float32List(minSilenceFrames * channels);
    _tail = Float32List(keptFrames * channels);
  }

  /// Number of valid samples in the last returned output.
  int get outputCount => _outputCount;

  /// Total number of dropped frames since last reset.
  int get skippedFrames => _skippedFrames;

  @override
  void reset() {
    _pendingFrames = 0;
    _tailFrames = 0;
    _tailWrite = 0;
    _skipping = false;
    _skippedFrames = 0;
    _outputCount = 0;
  }

  /// Processes interleaved float samples.
  Float32List processSamples(Float32List samples, int count) {
    if (!isEnabled) {
      _outputCount = count;
      return samples;
    }

    _grow(count + (_pendingFrames + keptFrames) * channels);
    int produced = 0;
    int index = 0;

    while (index + channels <= count) {
      if (_isSilent(samples, index)) {
        if (_skipping) {
          final at = _tailWrite * channels;
          _tail.setRange(at, at + channels, samples, index);
          _tailWrite = (_tailWrite + 1) % keptFrames;
          _tailFrames = math.min(_tailFrames + 1, keptFrames);
          _skippedFrames++;
        } else {
          final at = _pendingFrames * channels;
          _pending.setRange(at, at + channels, samples, index);
          _pendingFrames++;

          if (_pendingFrames >= minSilenceFrames) {
            produced = _emit(_pending, keptFrames * channels, produced, attenuate: true);
            _skippedFrames += (_pendingFrames - keptFrames);
            _pendingFrames = 0;
            _tailFrames = 0;
            _tailWrite = 0;
            _skipping = true;
          }
        }
      } else {
        if (_skipping) {
          produced = _emitTail(produced);
        } else if (_pendingFrames > 0) {
          produced = _emit(_pending, _pendingFrames * channels, produced, attenuate: false);
        }
        _pendingFrames = 0;
        _skipping = false;
        _grow(produced + channels);
        _output.setRange(produced, produced + channels, samples, index);
        produced += channels;
      }
      index += channels;
    }

    _outputCount = produced;
    return _output;
  }

  @override
  void process(AudioBlock block) {
    if (!isEnabled || block.sampleCount == 0) return;
    final processed = processSamples(block.samples, block.sampleCount);
    final producedFrames = _outputCount ~/ channels;

    if (producedFrames <= block.capacityFrames) {
      block.samples.setRange(0, _outputCount, processed);
      block.setFrameCount(producedFrames);
    } else {
      final fitSamples = block.capacityFrames * channels;
      block.samples.setRange(0, fitSamples, processed);
      block.setFrameCount(block.capacityFrames);
    }
  }

  int _emitTail(int produced) {
    if (_tailFrames == 0) return produced;
    _grow(produced + _tailFrames * channels);
    int at = produced;
    final start = (_tailFrames < keptFrames) ? 0 : _tailWrite;

    for (int step = 0; step < _tailFrames; step++) {
      final frame = (start + step) % keptFrames;
      final srcAt = frame * channels;
      _output.setRange(at, at + channels, _tail, srcAt);
      at += channels;
    }

    for (int i = produced; i < at; i++) {
      _output[i] *= keptVolume;
    }

    _tailFrames = 0;
    _tailWrite = 0;
    return at;
  }

  int _emit(Float32List source, int length, int produced, {required bool attenuate}) {
    _grow(produced + length);
    _output.setRange(produced, produced + length, source, 0);
    if (attenuate) {
      for (int i = produced; i < produced + length; i++) {
        _output[i] *= keptVolume;
      }
    }
    return produced + length;
  }

  bool _isSilent(Float32List samples, int at) {
    for (int ch = 0; ch < channels; ch++) {
      if (samples[at + ch].abs() > threshold) {
        return false;
      }
    }
    return true;
  }

  void _grow(int required) {
    if (_output.length < required) {
      final newCap = math.max(required, _output.length * 2);
      _output = Float32List(newCap);
    }
  }
}
