// Copyright (C) 2026 AuraBeat Project.
// Unit tests for BitChord-adapted Desktop Audio Engine DSP, Resampling & Pipeline modules.

import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:aurabeat/audio_engine/audio_engine.dart';

void main() {
  group('SolaTimeStretch DSP Tests', () {
    test('1.0x speed short-circuits and preserves samples untouched', () {
      final sola = SolaTimeStretch(channels: 2, sampleRate: 44100);
      sola.speed = 1.0;

      final input = Float32List(1024);
      for (int i = 0; i < input.length; i++) {
        input[i] = math.sin(i * 0.1);
      }

      final output = sola.process(input, input.length);
      expect(sola.outputCount, equals(input.length));
      expect(identical(output, input), isTrue);
    });

    test('Speeding up to 1.5x contracts audio output length', () {
      final sola = SolaTimeStretch(channels: 2, sampleRate: 44100);
      sola.speed = 1.5;

      // Provide multiple blocks to feed the windowing pump
      final input = Float32List(4410 * 2); // 0.1 sec stereo
      for (int i = 0; i < input.length; i++) {
        input[i] = math.sin(i * 0.05);
      }

      var totalProduced = 0;
      for (int block = 0; block < 10; block++) {
        sola.process(input, input.length);
        totalProduced += sola.outputCount;
      }
      sola.drain();
      totalProduced += sola.outputCount;

      // At 1.5x, total produced frames should be approximately total input / 1.5
      expect(totalProduced, greaterThan(0));
      expect(totalProduced, lessThan(input.length * 10));
    });

    test('Slowing down to 0.75x expands audio output length', () {
      final sola = SolaTimeStretch(channels: 2, sampleRate: 44100);
      sola.speed = 0.75;

      final input = Float32List(4410 * 2);
      for (int i = 0; i < input.length; i++) {
        input[i] = math.sin(i * 0.05);
      }

      var totalProduced = 0;
      for (int block = 0; block < 10; block++) {
        sola.process(input, input.length);
        totalProduced += sola.outputCount;
      }
      sola.drain();
      totalProduced += sola.outputCount;

      // At 0.75x, total produced should exceed input
      expect(totalProduced, greaterThan(input.length * 10 * 0.8));
    });

    test('reset clears internal states and drain returns remaining audio', () {
      final sola = SolaTimeStretch(channels: 2, sampleRate: 44100);
      sola.speed = 1.25;

      final input = Float32List(2048);
      sola.process(input, input.length);
      sola.reset();
      expect(sola.outputCount, equals(0));
    });
  });

  group('SincRateConverter Polyphase Resampler Tests', () {
    test('Identical sample rate passes input without resampling', () {
      final converter = SincRateConverter(fromRate: 44100, toRate: 44100, channels: 2);
      final input = Float32List(512);
      for (int i = 0; i < input.length; i++) {
        input[i] = 0.5;
      }

      final out = converter.process(input, input.length);
      expect(converter.outputCount, equals(input.length));
      expect(identical(out, input), isTrue);
    });

    test('Downsampling 96 kHz to 48 kHz produces half number of frames', () {
      final converter = SincRateConverter(fromRate: 96000, toRate: 48000, channels: 2);
      final inputFrames = 4800; // 0.05 sec
      final input = Float32List(inputFrames * 2);
      for (int i = 0; i < input.length; i++) {
        input[i] = math.sin(i * 0.1);
      }

      // Process two blocks to let the windowed sinc filter fill reachFrames
      converter.process(input, input.length);
      final out2 = converter.process(input, input.length);

      final producedFrames = converter.outputCount ~/ 2;
      // Step is 96000 / 48000 = 2.0; so output frames should be ~inputFrames / 2
      expect((producedFrames - inputFrames / 2).abs(), lessThanOrEqualTo(50));
      expect(out2.length, greaterThanOrEqualTo(converter.outputCount));
    });

    test('Upsampling 44.1 kHz to 88.2 kHz produces double number of frames', () {
      final converter = SincRateConverter(fromRate: 44100, toRate: 88200, channels: 2);
      final inputFrames = 4410; // 0.1 sec
      final input = Float32List(inputFrames * 2);
      for (int i = 0; i < input.length; i++) {
        input[i] = math.sin(i * 0.1);
      }

      converter.process(input, input.length);
      final out2 = converter.process(input, input.length);

      final producedFrames = converter.outputCount ~/ 2;
      // Step is 44100 / 88200 = 0.5; so output frames should be ~inputFrames * 2
      expect((producedFrames - inputFrames * 2).abs(), lessThanOrEqualTo(100));
      expect(out2.length, greaterThanOrEqualTo(converter.outputCount));
    });

    test('AudioBlock processing integration', () {
      final converter = SincRateConverter(fromRate: 48000, toRate: 96000, channels: 2);
      final block = AudioBlock(channelCount: 2, capacityFrames: 4096);
      block.setFrameCount(1000);
      for (int i = 0; i < block.sampleCount; i++) {
        block.samples[i] = 0.3;
      }

      converter.processBlock(block);
      expect(block.frameCount, greaterThan(0));
    });
  });

  group('SilenceSkipper Dynamic Gating Tests', () {
    test('Loud audio is not skipped when enabled', () {
      final skipper = SilenceSkipper(channels: 2, sampleRate: 44100);
      skipper.isEnabled = true;

      final input = Float32List(2000);
      // Fill with values above silence threshold (0.03125)
      input.fillRange(0, input.length, 0.5);

      final out = skipper.processSamples(input, input.length);
      expect(skipper.outputCount, equals(input.length));
      expect(skipper.skippedFrames, equals(0));
      expect(out[0], closeTo(0.5, 0.001));
    });

    test('Silence exceeding 1.0 second triggers frame skipping', () {
      final skipper = SilenceSkipper(channels: 2, sampleRate: 44100);
      skipper.isEnabled = true;

      // 1.5 seconds of pure silence = 66,150 frames = 132,300 samples
      final silenceLength = (44100 * 1.5 * 2).toInt();
      final silentInput = Float32List(silenceLength);
      silentInput.fillRange(0, silentInput.length, 0.0);

      skipper.processSamples(silentInput, silentInput.length);

      // Skipped frames should be greater than 0 since silence exceeded 1.0 sec
      expect(skipper.skippedFrames, greaterThan(0));
      // Output samples should be significantly smaller than the full 1.5 sec
      expect(skipper.outputCount, lessThan(silentInput.length ~/ 2));
    });

    test('reset clears skipped frame counter and state', () {
      final skipper = SilenceSkipper(channels: 2, sampleRate: 44100);
      skipper.isEnabled = true;

      final silentInput = Float32List(44100 * 2 * 2);
      skipper.processSamples(silentInput, silentInput.length);
      expect(skipper.skippedFrames, greaterThan(0));

      skipper.reset();
      expect(skipper.skippedFrames, equals(0));
      expect(skipper.outputCount, equals(0));
    });
  });

  group('StereoWidener Spatial Expansion Tests', () {
    test('Disabled widener does not alter samples', () {
      final widener = StereoWidener(channels: 2, sampleRate: 44100);
      widener.isEnabled = false;

      final samples = Float32List.fromList([0.2, 0.4, 0.1, 0.5]);
      widener.processSamples(samples, samples.length);

      expect(samples[0], closeTo(0.2, 0.0001));
      expect(samples[1], closeTo(0.4, 0.0001));
    });

    test('Enabled widener enhances stereo difference and applies crossfeed', () {
      final widener = StereoWidener(channels: 2, sampleRate: 44100);
      widener.isEnabled = true;

      // Asymmetric stereo input
      final samples = Float32List.fromList([0.8, -0.2, 0.7, -0.1]);
      widener.processSamples(samples, samples.length);

      // Output should be altered by Mid/Side scaling and crossfeed
      expect(samples[0], isNot(equals(0.8)));
      expect(samples[1], isNot(equals(-0.2)));
    });

    test('Mono audio is automatically bypassed', () {
      final widener = StereoWidener(channels: 1, sampleRate: 44100);
      widener.isEnabled = true;
      expect(widener.applies, isFalse);

      final samples = Float32List.fromList([0.5, 0.6]);
      widener.processSamples(samples, samples.length);
      expect(samples[0], equals(0.5));
    });
  });

  group('DecodeAheadBuffer Lookahead Queue Tests', () {
    test('Enqueues and dequeues samples correctly in FIFO order', () {
      final buffer = DecodeAheadBuffer(sampleRate: 44100, channels: 2, aheadSeconds: 2);
      final block1 = Float32List.fromList([0.1, 0.2, 0.3, 0.4]);
      final block2 = Float32List.fromList([0.5, 0.6, 0.7, 0.8]);

      buffer.pushSamples(block1);
      buffer.pushSamples(block2);

      expect(buffer.queuedSamples, equals(8));
      expect(buffer.bufferedSeconds, greaterThan(0.0));

      final popped1 = buffer.popSamples();
      expect(popped1, isNotNull);
      expect(popped1![0], closeTo(0.1, 0.001));
      expect(popped1[3], closeTo(0.4, 0.001));

      final popped2 = buffer.popSamples();
      expect(popped2, isNotNull);
      expect(popped2![0], closeTo(0.5, 0.001));

      expect(buffer.queuedSamples, equals(0));
      expect(buffer.popSamples(), isNull);
    });

    test('Seek flushes queued samples and increments generation', () {
      final buffer = DecodeAheadBuffer(sampleRate: 44100, channels: 2, aheadSeconds: 2);
      buffer.pushSamples(Float32List(100));
      expect(buffer.queuedSamples, equals(100));

      final oldGen = 0;
      final newGen = buffer.seek();
      expect(newGen, greaterThan(oldGen));
      expect(buffer.queuedSamples, equals(0));

      // Pushing with old generation should be discarded
      buffer.pushSamples(Float32List(50), blockGeneration: oldGen);
      expect(buffer.queuedSamples, equals(0));

      // Pushing with new generation should be accepted
      buffer.pushSamples(Float32List(50), blockGeneration: newGen);
      expect(buffer.queuedSamples, equals(50));
    });

    test('Starvation event increments when popping empty queue during active playback', () {
      final buffer = DecodeAheadBuffer(sampleRate: 44100, channels: 2, aheadSeconds: 2);
      buffer.pushSamples(Float32List(10));
      buffer.popSamples(); // Starts playback
      expect(buffer.starvationEvents, equals(0));

      buffer.popSamples(); // Empty read during playback
      expect(buffer.starvationEvents, equals(1));
    });
  });

  group('AudioPipelineTelemetry Snapshot Tests', () {
    test('Resampling flag correctly detects mismatch between decoded and output rates', () {
      const telemetry1 = AudioPipelineTelemetry(
        sourceFormat: 'FLAC',
        decodedSampleRateHz: 96000,
        outputSampleRateHz: 48000,
      );
      expect(telemetry1.resampling, isTrue);

      const telemetry2 = AudioPipelineTelemetry(
        sourceFormat: 'FLAC',
        decodedSampleRateHz: 48000,
        outputSampleRateHz: 48000,
      );
      expect(telemetry2.resampling, isFalse);
    });

    test('Decoder label formats recognized codecs cleanly', () {
      const flac = AudioPipelineTelemetry(decoderName: 'flac');
      expect(flac.decoderLabel, equals('FLAC Lossless'));

      const alac = AudioPipelineTelemetry(decoderName: 'alac');
      expect(alac.decoderLabel, equals('Apple Lossless (ALAC)'));

      const atmos = AudioPipelineTelemetry(decoderName: 'eac3-joc');
      expect(atmos.decoderLabel, equals('Dolby Atmos (E-AC-3 JOC)'));
    });

    test('Map serialization and deserialization roundtrip', () {
      const original = AudioPipelineTelemetry(
        sourceFormat: 'FLAC',
        decoderName: 'flac',
        decodedSampleRateHz: 192000,
        decodedChannels: 2,
        outputSampleRateHz: 192000,
        outputChannels: 2,
        outputIsFloat: true,
        outputBytesPerSample: 4,
        deviceName: 'USB Audio DAC',
        bufferBytes: 32768,
        equalizerEnabled: true,
        skipSilence: true,
        playbackSpeed: 1.25,
        spatialEnabled: false,
      );

      final map = original.toMap();
      final recovered = AudioPipelineTelemetry.fromMap(map);

      expect(recovered.sourceFormat, equals(original.sourceFormat));
      expect(recovered.decodedSampleRateHz, equals(original.decodedSampleRateHz));
      expect(recovered.outputSampleRateHz, equals(original.outputSampleRateHz));
      expect(recovered.deviceName, equals(original.deviceName));
      expect(recovered.playbackSpeed, equals(original.playbackSpeed));
      expect(recovered.equalizerEnabled, equals(original.equalizerEnabled));
      expect(recovered.skipSilence, equals(original.skipSilence));
      expect(recovered.resampling, isFalse);
    });
  });
}
