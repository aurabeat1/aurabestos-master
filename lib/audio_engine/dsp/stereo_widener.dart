// Copyright (C) 2026 AuraBeat Project.
// Direct 1:1 port of BitChord Desktop 1.8 audio engine (DesktopAudioProcessors.kt: DesktopSpatialAudio).

import 'dart:math' as math;
import 'dart:typed_data';
import '../pcm/audio_block.dart';
import 'audio_processor.dart';

/// Desktop Spatial Audio implementation ported directly from BitChord Desktop 1.8.
///
/// Widens stereo tracks for a more immersive feel using Mid/Side expansion,
/// 15ms opposite-ear head-shadow delay, single-pole lowpass filter, crossfeed,
/// and -1.72 dB anti-clipping makeup attenuation.
/// Automatically disabled for mono sources or genuine Dolby Atmos streams.
class DesktopSpatialAudio implements AudioProcessor {
  static const int delayMs = 15;

  final int channels;
  final int sampleRate;

  @override
  String get name => 'DesktopSpatialAudio';

  @override
  bool isEnabled = false;

  /// Spatial expansion only applies to 2-channel stereo.
  bool get applies => channels == 2;

  final double widthGain = 2.5;
  final double outputGain = 0.82;
  final double crossfeedGain = 0.2;
  final double lowpassCoeff = 0.3;

  late final int delayFrames;
  late Float32List _delayLeft;
  late Float32List _delayRight;
  int _delayIndex = 0;
  double _lowpassLeft = 0.0;
  double _lowpassRight = 0.0;

  DesktopSpatialAudio({
    this.channels = 2,
    this.sampleRate = 44100,
  }) {
    assert(channels > 0, 'channels must be positive');
    assert(sampleRate > 0, 'sampleRate must be positive');

    delayFrames = math.max(1, (sampleRate * delayMs / 1000.0).round());
    _delayLeft = Float32List(delayFrames);
    _delayRight = Float32List(delayFrames);
  }

  @override
  void reset() {
    _delayLeft.fillRange(0, _delayLeft.length, 0.0);
    _delayRight.fillRange(0, _delayRight.length, 0.0);
    _delayIndex = 0;
    _lowpassLeft = 0.0;
    _lowpassRight = 0.0;
  }

  /// Processes interleaved float samples in-place.
  void processSamples(Float32List samples, int count) {
    if (!isEnabled || !applies) return;

    int index = 0;
    while (index + 1 < count) {
      final left = samples[index];
      final right = samples[index + 1];

      final mid = (left + right) * 0.5;
      final side = (left - right) * 0.5 * widthGain;
      double widenedLeft = mid + side;
      double widenedRight = mid - side;

      _lowpassLeft += lowpassCoeff * (_delayRight[_delayIndex] - _lowpassLeft);
      _lowpassRight += lowpassCoeff * (_delayLeft[_delayIndex] - _lowpassRight);
      widenedLeft += _lowpassLeft * crossfeedGain;
      widenedRight += _lowpassRight * crossfeedGain;

      _delayLeft[_delayIndex] = left;
      _delayRight[_delayIndex] = right;
      _delayIndex = (_delayIndex + 1) % delayFrames;

      samples[index] = widenedLeft * outputGain;
      samples[index + 1] = widenedRight * outputGain;
      index += 2;
    }
  }

  @override
  void process(AudioBlock block) {
    if (!isEnabled || !applies || block.sampleCount == 0) return;
    processSamples(block.samples, block.sampleCount);
  }
}

/// Backward compatibility alias for DesktopSpatialAudio.
typedef StereoWidener = DesktopSpatialAudio;
