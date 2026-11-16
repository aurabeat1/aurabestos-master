// Copyright (C) 2026 AuraBeat Project.
// Adapted from BitChord Desktop audio engine (SOLA time-stretch DSP).

import 'dart:math' as math;
import 'dart:typed_data';
import '../pcm/audio_block.dart';

/// Pitch-preserving time-stretch DSP based on the Synchronized Overlap-Add (SOLA) algorithm.
///
/// Allows smooth, artifact-free playback speed changes from 0.25x to 3.0x without pitch shifts.
/// When speed is 1.0x, it short-circuits smoothly without transient smearing.
class SolaTimeStretch {
  static const double joinMargin = 0.001;

  final int channels;
  final int sampleRate;

  /// Playback speed ratio (e.g. 1.0 for normal, 0.5 for half speed, 2.0 for double speed).
  double _speed = 1.0;

  /// Half window length in frames.
  late final int hop;

  /// Search range frames on either side to find optimal phase join.
  late final int search;

  Float32List _pending = Float32List(0);
  int _pendingFrames = 0;
  late Float32List _tail;
  bool _hasTail = false;

  int _readFrom = 0;
  int _lastJoin = 0;
  int _lastOffset = 0;
  Float32List _output = Float32List(0);
  bool _engaged = false;

  int _outputCount = 0;

  SolaTimeStretch({
    this.channels = 2,
    this.sampleRate = 44100,
  }) {
    assert(channels > 0, 'channels must be positive');
    assert(sampleRate > 0, 'sampleRate must be positive');
    hop = math.max(64, (sampleRate * 0.028).round());
    search = math.max(16, (sampleRate * 0.007).round());
    _tail = Float32List(hop * channels);
  }

  double get speed => _speed;
  set speed(double value) {
    _speed = value.clamp(0.25, 3.0);
  }

  /// Number of valid samples in the last returned output buffer.
  int get outputCount => _outputCount;

  /// Stretches interleaved float samples.
  Float32List process(Float32List input, int count) {
    final rate = _speed;
    if ((rate - 1.0).abs() < 0.001 && !_engaged) {
      reset();
      _outputCount = count;
      return input;
    }
    _engaged = true;

    _append(input, count);
    final advance = math.max(1, (hop * rate).round());
    final needed = 2 * hop + search;
    int produced = 0;
    int read = _readFrom;

    while (_pendingFrames - read >= needed + search) {
      produced = _window(read, produced);
      read += advance;
    }

    final dropLimit = _hasTail ? (_lastJoin + hop) : read;
    final drop = math.max(0, math.min(read - search, dropLimit));
    _consume(drop);
    _readFrom = read - drop;
    _lastJoin -= drop;
    _outputCount = produced;
    return _output;
  }

  /// Drains any remaining audio held in buffer (e.g. track end).
  Float32List drain() {
    final from = _hasTail ? (_lastJoin + hop) : _readFrom;
    final rest = math.max(0, _pendingFrames - from);
    _grow(rest * channels);
    if (rest > 0) {
      _output.setRange(0, rest * channels, _pending, from * channels);
    }
    reset();
    _outputCount = rest * channels;
    return _output;
  }

  /// Convenience wrapper for processing canonical [AudioBlock].
  void processBlock(AudioBlock block) {
    if (block.sampleCount == 0) return;
    final processed = process(block.samples, block.sampleCount);
    if (identical(processed, block.samples)) {
      block.setFrameCount(_outputCount ~/ channels);
      return;
    }
    final producedFrames = _outputCount ~/ channels;
    if (producedFrames <= block.capacityFrames) {
      block.samples.setRange(0, _outputCount, processed);
      block.setFrameCount(producedFrames);
    } else {
      // Fit what we can into the block capacity
      final fitSamples = block.capacityFrames * channels;
      block.samples.setRange(0, fitSamples, processed);
      block.setFrameCount(block.capacityFrames);
    }
  }

  int _window(int read, int produced) {
    final at = _hasTail ? (read + _bestOffset(read)) : read;
    _lastJoin = at;
    _grow(produced + hop * channels);

    for (int frame = 0; frame < hop; frame++) {
      final weight = frame / hop;
      for (int channel = 0; channel < channels; channel++) {
        final incoming = _pending[(at + frame) * channels + channel];
        final outgoing = _hasTail ? _tail[frame * channels + channel] : incoming;
        _output[produced + frame * channels + channel] =
            outgoing * (1.0 - weight) + incoming * weight;
      }
    }

    final tailSrcStart = (at + hop) * channels;
    _tail.setRange(0, hop * channels, _pending, tailSrcStart);
    _hasTail = true;
    _lastOffset = at - read;
    return produced + hop * channels;
  }

  int _bestOffset(int from) {
    int bestOffset = _lastOffset.clamp(-search, search);
    double best = _score(from + bestOffset);
    int offset = -search;

    while (offset <= search) {
      if (offset != bestOffset) {
        final candidate = _score(from + offset);
        if (candidate > best + joinMargin * best.abs()) {
          best = candidate;
          bestOffset = offset;
        }
      }
      offset++;
    }
    return bestOffset;
  }

  double _score(int start) {
    if (start < 0 || start + hop > _pendingFrames) return double.negativeInfinity;
    double dot = 0.0;
    double energy = 0.0;
    int frame = 0;

    // Subsample every 4th frame for high performance normalized cross-correlation
    while (frame < hop) {
      double t = 0.0;
      double p = 0.0;
      for (int channel = 0; channel < channels; channel++) {
        t += _tail[frame * channels + channel];
        p += _pending[(start + frame) * channels + channel];
      }
      dot += t * p;
      energy += p * p;
      frame += 4;
    }

    return dot / math.sqrt(energy + 1e-9);
  }

  void _append(Float32List input, int count) {
    final frames = count ~/ channels;
    final required = (_pendingFrames + frames) * channels;
    if (_pending.length < required) {
      final newCap = math.max(required, _pending.length * 2);
      final newPending = Float32List(newCap);
      if (_pendingFrames > 0) {
        newPending.setRange(0, _pendingFrames * channels, _pending);
      }
      _pending = newPending;
    }
    _pending.setRange(_pendingFrames * channels, (_pendingFrames + frames) * channels, input, 0);
    _pendingFrames += frames;
  }

  void _consume(int frames) {
    if (frames <= 0) return;
    final remaining = _pendingFrames - frames;
    if (remaining > 0) {
      _pending.setRange(0, remaining * channels, _pending, frames * channels);
    }
    _pendingFrames = remaining;
  }

  void _grow(int required) {
    if (_output.length < required) {
      final newCap = math.max(required, _output.length * 2);
      _output = Float32List(newCap);
    }
  }

  /// Resets internal state on track change or seek.
  void reset() {
    _pendingFrames = 0;
    _hasTail = false;
    _engaged = false;
    _readFrom = 0;
    _lastJoin = 0;
    _lastOffset = 0;
    _outputCount = 0;
  }
}
