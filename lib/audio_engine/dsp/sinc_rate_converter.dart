// Copyright (C) 2026 AuraBeat Project.
// Adapted from BitChord Desktop audio engine (Windowed-Sinc Polyphase Sample Rate Converter).

import 'dart:math' as math;
import 'dart:typed_data';
import '../pcm/audio_block.dart';

/// Windowed-sinc polyphase sample rate converter with Blackman windowing and anti-aliasing cutoff.
///
/// Converts interleaved float audio from one sample rate to another while preserving pitch.
/// When downsampling (e.g. 192 kHz -> 48 kHz), it cleanly filters out frequencies above the output
/// Nyquist rate with a 0.95 cutoff margin and 24 zero-crossings to prevent aliasing distortion.
class SincRateConverter {
  static const int zeroCrossings = 24;
  static const int tableResolution = 512;
  static const double cutoffMargin = 0.95;

  final int fromRate;
  final int toRate;
  final int channels;

  /// Input frames advanced per output frame.
  late final double step;

  /// Cutoff as a fraction of the input Nyquist rate.
  late final double cutoff;

  /// Kernel reach in input frames.
  late final double reach;
  late final int reachFrames;

  /// Precomputed windowed sinc lookup table.
  late final Float32List table;

  /// Input buffer held for the kernel reach.
  Float32List _held = Float32List(0);
  int _heldFrames = 0;

  /// Current interpolation playhead position in frames of [_held].
  double _position = 0.0;

  Float32List _output = Float32List(0);
  int _outputCount = 0;

  SincRateConverter({
    required this.fromRate,
    required this.toRate,
    this.channels = 2,
  }) {
    assert(fromRate > 0, 'fromRate must be positive: $fromRate');
    assert(toRate > 0, 'toRate must be positive: $toRate');
    assert(channels > 0, 'channels must be positive: $channels');

    step = fromRate / toRate;
    cutoff = math.min(1.0, toRate / fromRate) * cutoffMargin;
    reach = zeroCrossings / cutoff;
    reachFrames = reach.ceil();

    final tableSize = (reach * tableResolution).toInt() + 2;
    table = Float32List(tableSize);

    for (int index = 0; index < tableSize; index++) {
      final x = index / tableResolution;
      if (x >= reach) {
        table[index] = 0.0;
      } else {
        final arg = math.pi * cutoff * x;
        final sinc = (x == 0.0) ? 1.0 : math.sin(arg) / arg;
        // Blackman window over kernel span
        final w = 0.42 + 0.5 * math.cos(math.pi * x / reach) + 0.08 * math.cos(2 * math.pi * x / reach);
        table[index] = (cutoff * sinc * w).toDouble();
      }
    }

    reset();
  }

  /// Number of valid samples produced in the last conversion cycle.
  int get outputCount => _outputCount;

  /// Resets internal buffers and initializes pre-padding silence for the kernel skirt.
  void reset() {
    _held = Float32List(math.max(4096 * channels, reachFrames * 2 * channels));
    _held.fillRange(0, _held.length, 0.0);
    _heldFrames = reachFrames;
    _position = reachFrames.toDouble();
    _outputCount = 0;
  }

  /// Converts [count] interleaved samples from [input].
  Float32List process(Float32List input, int count) {
    if (fromRate == toRate) {
      _outputCount = count;
      return input;
    }

    _append(input, count);
    final capacity = (((_heldFrames - _position) / step).toInt() + 2) * channels;
    if (_output.length < capacity) {
      _output = Float32List(capacity);
    }

    int produced = 0;
    while (_position.floor() + reachFrames < _heldFrames) {
      _render(_position, produced);
      produced += channels;
      _position += step;
    }

    // Keep the samples that the next kernel reaches back to
    final keepFrom = math.max(0, _position.floor() - reachFrames);
    if (keepFrom > 0) {
      final samplesToKeep = (_heldFrames - keepFrom) * channels;
      if (samplesToKeep > 0) {
        _held.setRange(0, samplesToKeep, _held, keepFrom * channels);
      }
      _heldFrames -= keepFrom;
      _position -= keepFrom;
    }

    _outputCount = produced;
    return _output;
  }

  /// Convenience method to process an [AudioBlock].
  void processBlock(AudioBlock block) {
    if (block.sampleCount == 0 || fromRate == toRate) return;
    final converted = process(block.samples, block.sampleCount);
    final producedFrames = _outputCount ~/ channels;

    if (producedFrames <= block.capacityFrames) {
      block.samples.setRange(0, _outputCount, converted);
      block.setFrameCount(producedFrames);
    } else {
      final fitSamples = block.capacityFrames * channels;
      block.samples.setRange(0, fitSamples, converted);
      block.setFrameCount(block.capacityFrames);
    }
  }

  void _render(double at, int into) {
    final centre = at.floor();
    final fraction = at - centre;

    for (int channel = 0; channel < channels; channel++) {
      _output[into + channel] = 0.0;
    }

    int k = centre - reachFrames + 1;
    final last = centre + reachFrames;

    while (k <= last) {
      final distance = (fraction - (k - centre)).abs();
      final scaled = distance * tableResolution;
      final index = scaled.toInt();

      if (index < table.length - 1) {
        final blend = scaled - index;
        final weight = table[index] + (table[index + 1] - table[index]) * blend;
        final base = k * channels;

        if (base >= 0 && base + channels <= _held.length) {
          for (int channel = 0; channel < channels; channel++) {
            _output[into + channel] += _held[base + channel] * weight;
          }
        }
      }
      k++;
    }
  }

  void _append(Float32List input, int count) {
    final needed = _heldFrames * channels + count;
    if (_held.length < needed) {
      final newCap = math.max(needed, _held.length * 2);
      final newHeld = Float32List(newCap);
      if (_heldFrames > 0) {
        newHeld.setRange(0, _heldFrames * channels, _held);
      }
      _held = newHeld;
    }
    _held.setRange(_heldFrames * channels, _heldFrames * channels + count, input, 0);
    _heldFrames += count ~/ channels;
  }
}
