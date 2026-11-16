// Copyright (C) 2026 AuraBeat Project.
// Adapted from BitChord audio engine (Apache License 2.0).

import '../pcm/audio_block.dart';

// Clean interface for inline audio processing nodes operating on canonical [AudioBlock] samples.
abstract class FloatAudioProcessor {
  String get name;
  bool isEnabled = true;

  /// Processes the samples in [block] in-place or copies to an internal stage.
  void process(AudioBlock block);

  /// Resets internal filter states and histories (e.g. on seek or track boundary).
  void reset();
}

/// Backward-compatible alias for [FloatAudioProcessor].
typedef AudioProcessor = FloatAudioProcessor;

/// Chains multiple [FloatAudioProcessor] stages in deterministic series.
class DspChain {
  final List<FloatAudioProcessor> _processors = [];

  List<FloatAudioProcessor> get processors => List.unmodifiable(_processors);

  void add(FloatAudioProcessor processor) {
    _processors.add(processor);
  }

  void remove(FloatAudioProcessor processor) {
    _processors.remove(processor);
  }

  void clear() {
    _processors.clear();
  }

  /// Runs all active processors sequentially through [block].
  void process(AudioBlock block) {
    for (final p in _processors) {
      if (p.isEnabled) {
        p.process(block);
      }
    }
  }

  /// Resets all processors in the chain.
  void reset() {
    for (final p in _processors) {
      p.reset();
    }
  }
}

/// Backward-compatible alias for [DspChain].
typedef AudioDspChain = DspChain;
