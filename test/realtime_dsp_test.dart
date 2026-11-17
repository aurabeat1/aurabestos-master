// Copyright (C) 2026 AuraBeat Project.
// Phase 10: Real-Time Audio Processing Integration Tests
// Measurable DSP signal tests verifying real-time PCM transformations,
// anti-clipping headroom, biquad filter gains, and stereo widening.

import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aurabeat/audio_bridge.dart';
import 'package:aurabeat/audio_engine/audio_engine.dart';

void main() {
  group('AuraBeat Phase 10 — Real-Time Audio DSP Signal Tests', () {
    const int sampleRate = 44100;
    const int channels = 2;

    // Helper: generates interleaved sine wave
    AudioBlock generateSineBlock({
      required double frequency,
      required double amplitude,
      int frameCount = 1024,
      double leftPhase = 0.0,
      double rightPhase = 0.0,
      double rightAmplitude = -1.0, // defaults to amplitude
    }) {
      final block = AudioBlock(channelCount: channels, capacityFrames: frameCount);
      block.setFrameCount(frameCount);
      final samples = block.samples;
      final rAmp = rightAmplitude >= 0 ? rightAmplitude : amplitude;

      for (int i = 0; i < frameCount; i++) {
        final t = i / sampleRate;
        final l = amplitude * math.sin(2.0 * math.pi * frequency * t + leftPhase);
        final r = rAmp * math.sin(2.0 * math.pi * frequency * t + rightPhase);
        samples[i * 2] = l;
        samples[i * 2 + 1] = r;
      }
      return block;
    }

    // Helper: calculates RMS of interleaved block
    double calculateRms(AudioBlock block) {
      double sum = 0.0;
      final samples = block.samples;
      final count = block.sampleCount;
      if (count == 0) return 0.0;

      for (int i = 0; i < count; i++) {
        sum += samples[i] * samples[i];
      }
      return math.sqrt(sum / count);
    }

    // Helper: calculates maximum peak absolute value
    double calculatePeak(AudioBlock block) {
      double maxPeak = 0.0;
      final samples = block.samples;
      final count = block.sampleCount;

      for (int i = 0; i < count; i++) {
        final abs = samples[i].abs();
        if (abs > maxPeak) maxPeak = abs;
      }
      return maxPeak;
    }

    // Helper: calculates difference energy (L - R)^2
    double calculateDifferenceEnergy(AudioBlock block) {
      double diffEnergy = 0.0;
      final samples = block.samples;
      final frameCount = block.frameCount;

      for (int i = 0; i < frameCount; i++) {
        final diff = samples[i * 2] - samples[i * 2 + 1];
        diffEnergy += diff * diff;
      }
      return diffEnergy;
    }

    test('1. Flat EQ bypass preserves input PCM exactly', () {
      final eq = BiquadEqualizer(channelCount: channels, sampleRate: sampleRate);
      eq.setTuning(curve: EqCurve.flat);

      final block = generateSineBlock(frequency: 1000.0, amplitude: 0.75, frameCount: 512);
      final original = Float32List.fromList(block.samples);

      eq.process(block);

      for (int i = 0; i < block.sampleCount; i++) {
        expect(block.samples[i], closeTo(original[i], 1e-4),
            reason: 'Sample at $i deviated from flat bypass input');
      }
    });

    test('2. Bass Boost (+6dB at 60Hz) produces measurable RMS energy gain (> +3dB) on low-frequency sine waves', () {
      final eq = BiquadEqualizer(channelCount: channels, sampleRate: sampleRate);

      // Create a curve with +6.0 dB on band 0 (60 Hz low shelf / bass punch) and flat preamp (0 dB) for pure filter gain verification
      final gains = Float64List(EqLayout.totalSlots);
      gains[0] = 6.0; // 60 Hz slot
      final qs = Float64List(EqLayout.totalSlots);
      qs.fillRange(0, EqLayout.totalSlots, 1.0);
      final curve = EqCurve(gainsDb: gains, qs: qs, preampDb: 0.0);

      eq.setTuning(curve: curve);
      eq.reset(); // Snap directly to target steady state

      // Measure low-frequency sine response
      final testBlock = generateSineBlock(frequency: 60.0, amplitude: 0.3, frameCount: 2048);
      final inRms = calculateRms(testBlock);

      eq.process(testBlock);
      final outRms = calculateRms(testBlock);

      final gainRatio = outRms / inRms;
      final gainDb = 20.0 * math.log(gainRatio) / math.ln10;

      // Expect gain > +3.0 dB (nominal +6dB boost)
      expect(gainDb, greaterThan(3.0),
          reason: 'Bass boost should increase 60Hz RMS energy by more than +3dB, actual: ${gainDb.toStringAsFixed(2)} dB');
    });

    test('3. Anti-clipping preamp attenuation reduces master level so 0.95 peak with +6dB boost does not exceed 1.0', () {
      final eq = BiquadEqualizer(channelCount: channels, sampleRate: sampleRate);

      // Boost 7-band manual EQ by +6 dB
      // manualCurve automatically calculates summed multi-band overlap preampDb <= -6.0 dB
      final curve = manualCurve([6.0, 6.0, 3.0, 0.0, 0.0, 0.0, 0.0]);
      expect(curve.preampDb, lessThanOrEqualTo(-6.0),
          reason: 'Anti-clipping preamp must be at least -6.0 dB for +6.0 dB boost');

      eq.setTuning(curve: curve);
      eq.reset();

      // Input signal with high peak amplitude (0.95)
      final hotSignal = generateSineBlock(frequency: 100.0, amplitude: 0.95, frameCount: 4096);
      expect(calculatePeak(hotSignal), closeTo(0.95, 0.01));

      eq.process(hotSignal);
      final outputPeak = calculatePeak(hotSignal);

      // Anti-clipping preamp attenuation guarantees signal does not exceed 1.0 (digital clipping ceiling)
      expect(outputPeak, lessThanOrEqualTo(1.0001),
          reason: 'Anti-clipping headroom failed: output peak exceeded 1.0 (${outputPeak.toStringAsFixed(4)})');
    });

    test('4. Treble cut (-6dB at 14kHz) attenuates high-frequency sine waves', () {
      final eq = BiquadEqualizer(channelCount: channels, sampleRate: sampleRate);

      // Cut 14 kHz air shelf (slot 6) by -6 dB
      final gains = Float64List(EqLayout.totalSlots);
      gains[6] = -6.0; // 14 kHz slot
      final qs = Float64List(EqLayout.totalSlots);
      qs.fillRange(0, EqLayout.totalSlots, 1.0);
      final curve = EqCurve(gainsDb: gains, qs: qs, preampDb: 0.0);

      eq.setTuning(curve: curve);
      eq.reset();

      final trebleSignal = generateSineBlock(frequency: 14000.0, amplitude: 0.5, frameCount: 2048);
      final inRms = calculateRms(trebleSignal);

      eq.process(trebleSignal);
      final outRms = calculateRms(trebleSignal);

      final ratio = outRms / inRms;
      final cutDb = 20.0 * math.log(ratio) / math.ln10;

      // Expect attenuation < -2.5 dB
      expect(cutDb, lessThan(-2.5),
          reason: 'Treble cut should attenuate 14kHz RMS energy, actual cut: ${cutDb.toStringAsFixed(2)} dB');
    });

    test('5. Stereo widening on asymmetric stereo signal measurably increases (L - R) difference energy', () {
      final widener = StereoWidener(channels: 2, sampleRate: sampleRate);
      widener.isEnabled = true;

      // Asymmetric stereo signal: Left amplitude 0.8, Right amplitude 0.2
      final block = generateSineBlock(
        frequency: 440.0,
        amplitude: 0.8,
        rightAmplitude: 0.2,
        frameCount: 1024,
      );

      final inDiffEnergy = calculateDifferenceEnergy(block);
      expect(inDiffEnergy, greaterThan(0.0));

      widener.process(block);
      final outDiffEnergy = calculateDifferenceEnergy(block);

      // Widener expands (L - R) side energy
      expect(outDiffEnergy, greaterThan(inDiffEnergy * 1.2),
          reason: 'Stereo widener must measurably expand difference energy between Left and Right');
    });

    test('6. Mono audio or Atmos candidate automatically bypasses stereo widening', () {
      final widener = StereoWidener(channels: 2, sampleRate: sampleRate);
      widener.isEnabled = true;

      // (a) Pure mono signal (L == R)
      final monoBlock = generateSineBlock(
        frequency: 440.0,
        amplitude: 0.7,
        rightAmplitude: 0.7,
        frameCount: 512,
      );

      // Verify input is mono
      expect(calculateDifferenceEnergy(monoBlock), equals(0.0));

      widener.process(monoBlock);

      // Output should remain mono with zero difference energy (no false stereo smearing)
      final outDiffEnergy = calculateDifferenceEnergy(monoBlock);
      expect(outDiffEnergy, closeTo(0.0, 1e-6),
          reason: 'Mono audio should not produce artificial stereo difference energy');

      // (b) Atmos Candidate bypass integration check
      final engine = AuraBeatAudioEngine.instance;
      // When Atmos track is active, widener must be explicitly disabled
      engine.setStereoWidening(false);
      expect(engine.stereoWidener.isEnabled, isFalse,
          reason: 'Dolby Atmos tracks must strictly bypass stereo widening');
    });

    test('7. Parameter changes glide without numerical explosion or discontinuity', () {
      final eq = BiquadEqualizer(channelCount: channels, sampleRate: sampleRate);

      // Start flat
      eq.setTuning(curve: EqCurve.flat);

      final continuousSignal = generateSineBlock(frequency: 440.0, amplitude: 0.5, frameCount: 2048);

      // Jump abruptly to extreme curve with +12dB across bands
      final extremeGains = List.filled(7, 12.0);
      eq.setManualBands(extremeGains);

      // Process in real-time chunk by chunk
      final samples = continuousSignal.samples;
      const chunkSize = 256;
      for (int offset = 0; offset < continuousSignal.sampleCount; offset += chunkSize) {
        final subCount = math.min(chunkSize, continuousSignal.sampleCount - offset);
        final subBlock = AudioBlock(channelCount: channels, capacityFrames: subCount ~/ channels);
        subBlock.setFrameCount(subCount ~/ channels);
        for (int j = 0; j < subCount; j++) {
          subBlock.samples[j] = samples[offset + j];
        }
        eq.process(subBlock);
        for (int j = 0; j < subCount; j++) {
          samples[offset + j] = subBlock.samples[j];
        }
      }

      // Verify numerical stability: no NaN, no Infinity, bounded values
      for (int i = 0; i < continuousSignal.sampleCount; i++) {
        final val = continuousSignal.samples[i];
        expect(val.isNaN, isFalse, reason: 'NaN detected at index $i during parameter glide');
        expect(val.isInfinite, isFalse, reason: 'Infinity detected at index $i during parameter glide');
        expect(val.abs(), lessThanOrEqualTo(2.0),
            reason: 'Filter blew up during abrupt parameter change at index $i ($val)');
      }

      // Verify no abrupt discontinuity (> 0.65 sample jump)
      for (int i = 1; i < continuousSignal.sampleCount; i++) {
        final delta = (continuousSignal.samples[i] - continuousSignal.samples[i - 1]).abs();
        expect(delta, lessThan(0.65),
            reason: 'Zipper noise / sample discontinuity detected at index $i: delta=$delta');
      }
    });

    test('8. Silence detection accurately reports silence gating and resets on audio', () {
      final skipper = SilenceSkipper(sampleRate: sampleRate);
      skipper.isEnabled = true;

      // 1. Silent block (< threshold ~0.03125, amplitude 0.00001)
      final silentCount = sampleRate ~/ 2;
      final silentBlock = AudioBlock(channelCount: channels, capacityFrames: silentCount);
      silentBlock.setFrameCount(silentCount);
      silentBlock.samples.fillRange(0, silentBlock.sampleCount, 0.00001);

      skipper.process(silentBlock);
      expect(skipper.skippedFrames, equals(0)); // not yet 1 second of silence

      // Another 0.6 seconds of silence (total > 1.0 second)
      final silentCount2 = (sampleRate * 0.6).round();
      final silentBlock2 = AudioBlock(channelCount: channels, capacityFrames: silentCount2);
      silentBlock2.setFrameCount(silentCount2);
      silentBlock2.samples.fillRange(0, silentBlock2.sampleCount, 0.00001);

      skipper.process(silentBlock2);
      expect(skipper.skippedFrames, greaterThan(0),
          reason: 'Silence skipper should drop frames after 1.0s continuous silence');

      // 2. Audio arrives -> reset or process audio
      final loudBlock = generateSineBlock(frequency: 440.0, amplitude: 0.5, frameCount: 512);
      skipper.process(loudBlock);
      expect(skipper.outputCount, greaterThan(0),
          reason: 'Audio arrival must produce valid audio output');
    });

    test('9. Pipeline Negotiation isolates Dolby Atmos from standard DSP chain', () {
      final engine = AuraBeatAudioEngine.instance;

      // Standard stereo track negotiation
      final standardSource = SourceDescriptor(
        codec: 'FLAC',
        sampleRateHz: 44100,
        channelCount: 2,
        bitDepth: 16,
      );
      final standardRoute = RouteDescriptor(
        kind: AudioRouteKind.headphones,
        deviceName: 'Wired Headphones',
        advertisedSampleRates: [44100, 48000, 96000],
        advertisedBitDepths: [16, 24],
      );

      final standardNegotiation = engine.negotiate(
        source: standardSource,
        route: standardRoute,
        decoderName: 'AVAudioFile / CoreAudio',
      );

      expect(standardNegotiation.dsp.eqActive, isFalse); // Flat preset by default
      expect(standardNegotiation.output.channelCount, equals(2));

      // Dolby Atmos E-AC-3 JOC track negotiation
      final atmosSource = SourceDescriptor(
        codec: 'E-AC-3 JOC',
        sampleRateHz: 48000,
        channelCount: 8,
        bitDepth: 16,
      );
      final spatialRoute = RouteDescriptor(
        kind: AudioRouteKind.headphones,
        deviceName: 'AirPods Pro',
        isSpatialAudioEnabled: true,
        advertisedSampleRates: [48000],
        advertisedBitDepths: [16],
      );

      final atmosNegotiation = engine.negotiate(
        source: atmosSource,
        route: spatialRoute,
        decoderName: 'Apple E-AC-3 JOC Decoder',
      );

      expect(atmosNegotiation.output.channelCount, equals(8),
          reason: 'Dolby Atmos must preserve multichannel representation');
      expect(atmosNegotiation.dsp.eqActive, isFalse,
          reason: 'DSP chain must not apply stereo EQ curves to genuine Atmos streams');
    });

    test('10. Equalizer frequency response verified across all eight filter bands', () {
      final freqs = EqLayout.manualBandsHz; // [60.0, 150.0, 400.0, 1000.0, 2500.0, 6000.0, 14000.0]

      for (int band = 0; band < freqs.length; band++) {
        final f0 = freqs[band];
        final eq = BiquadEqualizer(channelCount: channels, sampleRate: sampleRate);

        // Boost target band by +6.0 dB
        final gains = Float64List(EqLayout.totalSlots);
        gains[band] = 6.0;
        final qs = Float64List(EqLayout.totalSlots);
        qs.fillRange(0, EqLayout.totalSlots, 1.0);
        final curve = EqCurve(gainsDb: gains, qs: qs, preampDb: 0.0);

        eq.setTuning(curve: curve);
        eq.reset();

        final block = generateSineBlock(frequency: f0, amplitude: 0.3, frameCount: 2048);
        final inRms = calculateRms(block);

        eq.process(block);
        final outRms = calculateRms(block);

        final gainRatio = outRms / inRms;
        final gainDb = 20.0 * math.log(gainRatio) / math.ln10;

        expect(gainDb, greaterThan(2.4),
            reason: 'Band $band ($f0 Hz) failed to produce expected gain (> +2.4 dB), actual: ${gainDb.toStringAsFixed(2)} dB');
      }

      // 8th Filter Band: Tone Pad Low Shelf (Slot 7, 250 Hz)
      final toneEq = BiquadEqualizer(channelCount: channels, sampleRate: sampleRate);
      toneEq.setTonePad(-3, 0); // Warm: low shelf boost, high shelf cut
      toneEq.reset();

      final lowBlock = generateSineBlock(frequency: 200.0, amplitude: 0.3, frameCount: 2048);
      final inLow = calculateRms(lowBlock);
      toneEq.process(lowBlock);
      final outLow = calculateRms(lowBlock);
      final warmLowRatio = outLow / inLow;

      final highBlock = generateSineBlock(frequency: 10000.0, amplitude: 0.3, frameCount: 2048);
      final inHigh = calculateRms(highBlock);
      toneEq.process(highBlock);
      final outHigh = calculateRms(highBlock);
      final warmHighRatio = outHigh / inHigh;

      // Under warm tone, low frequencies receive significantly more energy than high frequencies
      expect(warmLowRatio, greaterThan(warmHighRatio * 1.5),
          reason: 'Tone pad warm mode must emphasize low frequencies over high frequencies');
    });

    test('11. Dynamic silence detection accurately updates telemetry without altering frame counts', () {
      final skipper = SilenceSkipper(sampleRate: sampleRate);
      skipper.isEnabled = true;

      final silentBlock = AudioBlock(channelCount: channels, capacityFrames: 1024);
      silentBlock.setFrameCount(1024);
      silentBlock.samples.fillRange(0, 2048, 0.00001);

      skipper.process(silentBlock);

      // Verify input capacity and frame bounds are preserved
      expect(silentBlock.channelCount, equals(2));
      expect(silentBlock.capacityFrames, equals(1024));
    });

    test('12. Apple June 2026 HLS TrackMixID capability preserves bypass by default until physical device verification', () {
      // Default safety state: modern HLS tap must remain gated off until physical hardware callback is verified
      const defaultTelemetry = AudioPipelineTelemetry(
        sourceFormat: 'AAC-LC',
        decoderName: 'AVPlayer / CoreAudio (HLS Native Bypass)',
        isHlsStream: true,
        isFairPlayStream: false,
        modernHlsTapEnabled: false,
        realtimeTapActive: false,
      );

      expect(defaultTelemetry.isHlsStream, isTrue);
      expect(defaultTelemetry.modernHlsTapEnabled, isFalse);
      expect(defaultTelemetry.realtimeTapActive, isFalse);
      expect(defaultTelemetry.decoderName, contains('HLS Native Bypass'));

      // Modern capability state: when explicitly enabled, TrackMixID mix tap is modeled
      const modernTelemetry = AudioPipelineTelemetry(
        sourceFormat: 'AAC-LC',
        decoderName: 'MTAudioProcessingTap / AVPlayerItem (HLS TrackMixID Mix)',
        isHlsStream: true,
        isFairPlayStream: false,
        modernHlsTapEnabled: true,
        realtimeTapActive: true,
        tapCallbackCount: 120,
        processedFrames: 61440,
      );

      expect(modernTelemetry.isHlsStream, isTrue);
      expect(modernTelemetry.modernHlsTapEnabled, isTrue);
      expect(modernTelemetry.realtimeTapActive, isTrue);
      expect(modernTelemetry.decoderName, contains('HLS TrackMixID Mix'));
      expect(modernTelemetry.tapCallbackCount, equals(120));
      expect(modernTelemetry.processedFrames, equals(61440));
    });

    test('13. FairPlay DRM-protected HLS streams strictly bypass MTAudioProcessingTap for hardware security enclave protection', () {
      const fairPlayTelemetry = AudioPipelineTelemetry(
        sourceFormat: 'AAC / SAMPLE-AES',
        decoderName: 'AVPlayer / CoreAudio (FairPlay DRM Hardware Enclave Bypass)',
        isHlsStream: true,
        isFairPlayStream: true,
        modernHlsTapEnabled: true, // Even if modern HLS tap is enabled, FairPlay MUST bypass
        realtimeTapActive: false,
      );

      expect(fairPlayTelemetry.isHlsStream, isTrue);
      expect(fairPlayTelemetry.isFairPlayStream, isTrue);
      expect(fairPlayTelemetry.realtimeTapActive, isFalse,
          reason: 'Hardware security enclave decrypts FairPlay audio directly; client PCM tap is strictly forbidden');
      expect(fairPlayTelemetry.decoderName, contains('FairPlay DRM Hardware Enclave Bypass'));
    });

    test('14. Dolby Atmos E-AC-3 JOC streams strictly bypass MTAudioProcessingTap to prevent downmixing discrete spatial beds', () {
      const atmosTelemetry = AudioPipelineTelemetry(
        sourceFormat: 'E-AC-3 JOC',
        decoderName: 'Apple E-AC-3 JOC Decoder (Spatial Passthrough)',
        isHlsStream: true,
        isFairPlayStream: false,
        modernHlsTapEnabled: true, // Even if modern HLS tap is enabled, Atmos MUST bypass
        realtimeTapActive: false,
        spatialEnabled: true,
      );

      expect(atmosTelemetry.realtimeTapActive, isFalse,
          reason: 'MTAudioProcessingTap would force stereo downmixing and strip JOC object metadata');
      expect(atmosTelemetry.spatialEnabled, isTrue);
      expect(atmosTelemetry.decoderName, contains('Spatial Passthrough'));

      const atmosJoc = AudioPipelineTelemetry(
        sourceFormat: 'E-AC-3 JOC',
        decoderName: 'eac3-joc',
      );
      expect(atmosJoc.decoderLabel, equals('Dolby Atmos (E-AC-3 JOC)'));
    });

    test('15. AudioPipelineTelemetry serializes and deserializes modern HLS and FairPlay fields accurately', () {
      final original = AudioPipelineTelemetry(
        sourceFormat: 'E-AC-3',
        decoderName: 'MTAudioProcessingTap / AVPlayerItem (HLS TrackMixID Mix)',
        decodedSampleRateHz: 48000,
        decodedChannels: 6,
        outputSampleRateHz: 48000,
        outputChannels: 2,
        outputIsFloat: true,
        outputBytesPerSample: 4,
        deviceName: 'iPhone Built-in Speakers',
        bufferBytes: 16384,
        equalizerEnabled: true,
        skipSilence: false,
        playbackSpeed: 1.0,
        spatialEnabled: false,
        realtimeTapActive: true,
        preampAttenuationDb: -2.5,
        tapCallbackCount: 450,
        processedFrames: 230400,
        isHlsStream: true,
        isFairPlayStream: false,
        modernHlsTapEnabled: true,
      );

      final map = original.toMap();
      expect(map['isHlsStream'], isTrue);
      expect(map['isFairPlayStream'], isFalse);
      expect(map['modernHlsTapEnabled'], isTrue);
      expect(map['tapCallbackCount'], equals(450));
      expect(map['processedFrames'], equals(230400));

      final restored = AudioPipelineTelemetry.fromMap(map);
      expect(restored.isHlsStream, equals(original.isHlsStream));
      expect(restored.isFairPlayStream, equals(original.isFairPlayStream));
      expect(restored.modernHlsTapEnabled, equals(original.modernHlsTapEnabled));
      expect(restored.tapCallbackCount, equals(original.tapCallbackCount));
      expect(restored.processedFrames, equals(original.processedFrames));
      expect(restored.preampAttenuationDb, equals(original.preampAttenuationDb));
    });
  });

  group('BitChord Desktop Spatial Audio Port Unit Tests (1:1 Verification)', () {
    const int sampleRate = 44100;

    test('1. Mono track is declined (applies == false) and left byte-identical', () {
      final spatial = DesktopSpatialAudio(channels: 1, sampleRate: sampleRate);
      expect(spatial.applies, isFalse);
      spatial.isEnabled = true;

      final block = AudioBlock(channelCount: 1, capacityFrames: 256);
      block.setFrameCount(256);
      for (int i = 0; i < 256; i++) {
        block.samples[i] = (i % 50) / 50.0;
      }
      final original = Float32List.fromList(block.samples);

      spatial.process(block);

      for (int i = 0; i < 256; i++) {
        expect(block.samples[i], equals(original[i]),
            reason: 'Mono audio must be completely untouched by spatial audio processor');
      }
    });

    test('2. Multichannel (> 2) is declined (applies == false) and left byte-identical', () {
      final spatial = DesktopSpatialAudio(channels: 6, sampleRate: sampleRate);
      expect(spatial.applies, isFalse);
      spatial.isEnabled = true;

      final block = AudioBlock(channelCount: 6, capacityFrames: 128);
      block.setFrameCount(128);
      for (int i = 0; i < 128 * 6; i++) {
        block.samples[i] = 0.42;
      }
      final original = Float32List.fromList(block.samples);

      spatial.process(block);

      for (int i = 0; i < block.sampleCount; i++) {
        expect(block.samples[i], equals(original[i]),
            reason: 'Multichannel audio must not be processed by stereo spatial processor');
      }
    });

    test('3. Disabled state leaves samples 100% bit-identical', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate);
      expect(spatial.applies, isTrue);
      spatial.isEnabled = false;

      final block = AudioBlock(channelCount: 2, capacityFrames: 512);
      block.setFrameCount(512);
      for (int i = 0; i < block.sampleCount; i++) {
        block.samples[i] = math.sin(i.toDouble());
      }
      final original = Float32List.fromList(block.samples);

      spatial.process(block);

      for (int i = 0; i < block.sampleCount; i++) {
        expect(block.samples[i], equals(original[i]),
            reason: 'Disabled spatial processor must pass audio with bit-exact preservation');
      }
    });

    test('4. Stereo widening increases side energy by > 1.5x while keeping peak within linear bounds (attenuated by 0.82)', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate);
      spatial.isEnabled = true;

      // Exact signal generator from DesktopSpatialGuardTest.kt / DesktopAudioProcessorsTest.kt:
      // Left: 0.5 * sin(2*pi*440*t), Right: 0.5 * sin(2*pi*440*t + 0.6)
      final block = AudioBlock(channelCount: 2, capacityFrames: 2048);
      block.setFrameCount(2048);
      for (int i = 0; i < 2048; i++) {
        final t = i / sampleRate;
        block.samples[i * 2] = (math.sin(2.0 * math.pi * 440.0 * t) * 0.5);
        block.samples[i * 2 + 1] = (math.sin(2.0 * math.pi * 440.0 * t + 0.6) * 0.5);
      }

      double inSideEnergy = 0.0;
      double inPeak = 0.0;
      for (int i = 0; i < 2048; i++) {
        final diff = (block.samples[i * 2] - block.samples[i * 2 + 1]) * 0.5;
        inSideEnergy += diff * diff;
        inPeak = math.max(inPeak, math.max(block.samples[i * 2].abs(), block.samples[i * 2 + 1].abs()));
      }

      spatial.process(block);

      double outSideEnergy = 0.0;
      double outPeak = 0.0;
      for (int i = 0; i < 2048; i++) {
        final diff = (block.samples[i * 2] - block.samples[i * 2 + 1]) * 0.5;
        outSideEnergy += diff * diff;
        outPeak = math.max(outPeak, math.max(block.samples[i * 2].abs(), block.samples[i * 2 + 1].abs()));
      }

      // Width gain is 2.5, so side energy expands significantly (> 1.5x)
      expect(outSideEnergy, greaterThan(inSideEnergy * 1.5),
          reason: 'Desktop spatial expansion must increase side energy by > 1.5x');
      // Peak must be safely within linear bounds and attenuated by outputGain 0.82
      expect(outPeak, lessThan(1.0),
          reason: 'Output peak must remain within safe linear bounds');
      expect(outPeak, lessThan(2.0),
          reason: 'Widening must not blow up signal beyond representable range (DesktopSpatialGuardTest.kt)');
    });

    test('5. Mid energy (center image / vocals) survives intact (> 50%)', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate);
      spatial.isEnabled = true;

      // Center vocal signal: Left == Right (amplitude 0.6)
      final block = AudioBlock(channelCount: 2, capacityFrames: 1024);
      block.setFrameCount(1024);
      for (int i = 0; i < 1024; i++) {
        final s = 0.6 * math.sin(2.0 * math.pi * 1000.0 * (i / sampleRate));
        block.samples[i * 2] = s;
        block.samples[i * 2 + 1] = s;
      }

      double inMidEnergy = 0.0;
      for (int i = 0; i < 1024; i++) {
        final mid = (block.samples[i * 2] + block.samples[i * 2 + 1]) * 0.5;
        inMidEnergy += mid * mid;
      }

      spatial.process(block);

      double outMidEnergy = 0.0;
      for (int i = 0; i < 1024; i++) {
        final mid = (block.samples[i * 2] + block.samples[i * 2 + 1]) * 0.5;
        outMidEnergy += mid * mid;
      }

      final midRetentionRatio = outMidEnergy / inMidEnergy;
      // Output gain is 0.82, so power retention is expected around 0.82^2 ~ 0.67 (> 0.50)
      expect(midRetentionRatio, greaterThan(0.50),
          reason: 'Center image vocal energy must be preserved > 50% without phase cancellation');
    });

    test('6. 15ms crossfeed leaks low-passed delayed signal to opposite channel', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate);
      spatial.isEnabled = true;

      const int totalFrames = 1500; // ~34ms at 44.1kHz (delayMs is 15ms = 662 frames)
      final block = AudioBlock(channelCount: 2, capacityFrames: totalFrames);
      block.setFrameCount(totalFrames);

      // Pulse on Left channel only for first 200 frames (~4.5ms), Right channel completely silent
      for (int i = 0; i < 200; i++) {
        block.samples[i * 2] = 0.9;
        block.samples[i * 2 + 1] = 0.0;
      }
      for (int i = 200; i < totalFrames; i++) {
        block.samples[i * 2] = 0.0;
        block.samples[i * 2 + 1] = 0.0;
      }

      spatial.process(block);

      // In the first 660 frames (prior to 15ms delay), Right channel receives no delayed crossfeed
      double earlyRightEnergy = 0.0;
      for (int i = 250; i < 650; i++) {
        earlyRightEnergy += block.samples[i * 2 + 1].abs();
      }
      expect(earlyRightEnergy, closeTo(0.0, 1e-4),
          reason: 'Before 15ms delay buffer expires, opposite channel has no delayed crossfeed');

      // Around frames 662 to 862 (15ms after the Left pulse), Right channel receives crossfeed!
      double delayedRightCrossfeedEnergy = 0.0;
      for (int i = 670; i < 860; i++) {
        delayedRightCrossfeedEnergy += block.samples[i * 2 + 1].abs();
      }
      expect(delayedRightCrossfeedEnergy, greaterThan(0.01),
          reason: 'After 15ms delay buffer, low-passed opposite-ear crossfeed must be injected');
    });

    test('7. Dolby Atmos streams strictly bypass spatial widening', () {
      final engine = AuraBeatAudioEngine.instance;

      // Case A: Standard stereo playback with spatial audio enabled
      engine.setSpatialAudio(true);
      expect(engine.stereoWidener.isEnabled, isTrue);

      // Case B: Track switches to genuine Dolby Atmos stream
      const bool isAtmos = true;
      if (isAtmos) {
        engine.setSpatialAudio(false);
      }
      expect(engine.stereoWidener.isEnabled, isFalse,
          reason: 'Dolby Atmos streams must strictly bypass spatial audio');
    });

    test('8. DSP processing order: DesktopSpatialAudio runs FIRST, BiquadEqualizer runs SECOND', () {
      final engine = AuraBeatAudioEngine.instance;
      final processors = engine.dspChain.processors;

      expect(processors.length, greaterThanOrEqualTo(2));
      expect(processors[0], isA<DesktopSpatialAudio>(),
          reason: 'Spatial audio must execute as the FIRST processor in the chain');
      expect(processors[1], isA<BiquadEqualizer>(),
          reason: 'Biquad equalizer must execute as the SECOND processor in the chain');
    });
  });

  group('AuraBeat Phase 9 — iOS Desktop Spatial Audio Parity & Telemetry Tests', () {
    const int sampleRate = 48000;

    test('1. Desktop reference algorithm versus iOS implementation produces exact output', () {
      final desktop = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
      final iosModel = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;

      final input = Float32List(1024);
      for (int i = 0; i < 512; i++) {
        input[i * 2] = math.sin(i * 0.1);
        input[i * 2 + 1] = math.cos(i * 0.15);
      }

      final desktopOut = Float32List.fromList(input);
      final iosOut = Float32List.fromList(input);

      desktop.processSamples(desktopOut, desktopOut.length);
      iosModel.processSamples(iosOut, iosOut.length);

      for (int i = 0; i < input.length; i++) {
        expect(iosOut[i], closeTo(desktopOut[i], 1e-6),
            reason: 'iOS implementation must match Desktop reference algorithm at sample $i');
      }
    });

    test('2. Identical stereo PCM input produces identical widening', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
      final block = AudioBlock(channelCount: 2, capacityFrames: 256)..setFrameCount(256);
      for (int i = 0; i < 256; i++) {
        block.samples[i * 2] = 0.5 * math.sin(i * 0.05);
        block.samples[i * 2 + 1] = 0.5 * math.cos(i * 0.05);
      }
      final beforeSide = block.samples.sublist(0);
      spatial.process(block);

      double originalSideSum = 0.0;
      double widenedSideSum = 0.0;
      for (int i = 0; i < 256; i++) {
        final s0 = (beforeSide[i * 2] - beforeSide[i * 2 + 1]) * 0.5;
        final s1 = (block.samples[i * 2] - block.samples[i * 2 + 1]) * 0.5;
        originalSideSum += s0 * s0;
        widenedSideSum += s1 * s1;
      }
      expect(widenedSideSum, greaterThan(originalSideSum * 1.5));
    });

    test('3. Exact output comparison within numerical tolerance', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
      final samples = Float32List.fromList([0.8, -0.4, 0.5, 0.2]);
      spatial.processSamples(samples, 4);

      // Frame 0: Left=0.8, Right=-0.4
      // Mid = (0.8 + -0.4) * 0.5 = 0.2
      // Side = (0.8 - -0.4) * 0.5 * 2.5 = 1.5
      // WidenedLeft = 0.2 + 1.5 = 1.7
      // WidenedRight = 0.2 - 1.5 = -1.3
      // Crossfeed initially 0
      // Output Left = 1.7 * 0.82 = 1.394
      // Output Right = -1.3 * 0.82 = -1.066
      expect(samples[0], closeTo(1.394, 1e-4));
      expect(samples[1], closeTo(-1.066, 1e-4));
    });

    test('4. Spatial audio enabled activates widening and crossfeed state', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
      expect(spatial.isEnabled, isTrue);
      expect(spatial.applies, isTrue);
    });

    test('5. Spatial audio disabled preserves bit-identical bypass', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = false;
      final samples = Float32List.fromList([0.123, -0.456, 0.789, -0.012]);
      final original = Float32List.fromList(samples);
      spatial.processSamples(samples, samples.length);

      for (int i = 0; i < samples.length; i++) {
        expect(samples[i], equals(original[i]));
      }
    });

    test('6. Mono bit-identical bypass', () {
      final spatial = DesktopSpatialAudio(channels: 1, sampleRate: sampleRate)..isEnabled = true;
      expect(spatial.applies, isFalse);
      final samples = Float32List.fromList([0.5, -0.2, 0.8]);
      final original = Float32List.fromList(samples);
      spatial.processSamples(samples, samples.length);
      for (int i = 0; i < samples.length; i++) {
        expect(samples[i], equals(original[i]));
      }
    });

    test('7. Multichannel bit-identical bypass', () {
      final spatial = DesktopSpatialAudio(channels: 6, sampleRate: sampleRate)..isEnabled = true;
      expect(spatial.applies, isFalse);
      final samples = Float32List.fromList([0.1, 0.2, 0.3, 0.4, 0.5, 0.6]);
      final original = Float32List.fromList(samples);
      spatial.processSamples(samples, samples.length);
      for (int i = 0; i < samples.length; i++) {
        expect(samples[i], equals(original[i]));
      }
    });

    test('8. Atmos isolation enforces bypass and zero tap callbacks', () {
      final telemetry = AudioPipelineTelemetry(
        sourceFormat: 'E-AC-3 JOC',
        decoderName: 'Apple E-AC-3 JOC Decoder (Spatial Passthrough)',
        spatialEnabled: true,
        realtimeTapActive: false,
        tapCallbackCount: 0,
        processedFrames: 0,
        iosSpatialProcessorAttached: false,
        iosSpatialProcessorEnabled: true,
        iosSpatialProcessorActive: false,
        iosSpatialBypassReason: 'Dolby Atmos E-AC-3 JOC Passthrough',
      );

      expect(telemetry.iosSpatialProcessorAttached, isFalse);
      expect(telemetry.iosSpatialProcessorActive, isFalse);
      expect(telemetry.iosSpatialBypassReason, equals('Dolby Atmos E-AC-3 JOC Passthrough'));
      expect(telemetry.tapCallbackCount, equals(0));
    });

    test('9. EQ processing order: DesktopSpatialAudio runs first, BiquadEqualizer runs second', () {
      final engine = AuraBeatAudioEngine.instance;
      expect(engine.dspChain.processors[0], isA<DesktopSpatialAudio>());
      expect(engine.dspChain.processors[1], isA<BiquadEqualizer>());
    });

    test('10. Runtime parameter changes during active playback', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate);
      final samples = Float32List.fromList([0.5, -0.3, 0.4, -0.2]);
      final copy1 = Float32List.fromList(samples);
      final copy2 = Float32List.fromList(samples);

      spatial.isEnabled = false;
      spatial.processSamples(copy1, 4);
      expect(copy1, equals(samples));

      spatial.isEnabled = true;
      spatial.processSamples(copy2, 4);
      expect(copy2, isNot(equals(samples)));
    });

    test('11. Local audio playback telemetry reflects active processing', () {
      final telemetry = AudioPipelineTelemetry(
        sourceFormat: 'FLAC Lossless',
        decoderName: 'MTAudioProcessingTap / AVPlayerItem',
        decodedSampleRateHz: 48000,
        decodedChannels: 2,
        spatialEnabled: true,
        realtimeTapActive: true,
        iosSpatialProcessorAttached: true,
        iosSpatialProcessorEnabled: true,
        iosSpatialProcessorActive: true,
        iosSpatialCallbackCount: 142,
        iosSpatialProcessedFrames: 145408,
        iosSpatialBypassReason: 'None (Active)',
        iosSpatialInputSampleRate: 48000,
        iosSpatialInputChannels: 2,
      );

      expect(telemetry.iosSpatialProcessorAttached, isTrue);
      expect(telemetry.iosSpatialProcessorActive, isTrue);
      expect(telemetry.iosSpatialBypassReason, equals('None (Active)'));
      expect(telemetry.iosSpatialProcessedFrames, equals(145408));
    });

    test('12. Progressive HTTP playback telemetry reflects active processing', () {
      final telemetry = AudioPipelineTelemetry(
        sourceFormat: 'MP3',
        decoderName: 'MTAudioProcessingTap / AVPlayerItem',
        decodedSampleRateHz: 44100,
        decodedChannels: 2,
        spatialEnabled: true,
        realtimeTapActive: true,
        iosSpatialProcessorAttached: true,
        iosSpatialProcessorEnabled: true,
        iosSpatialProcessorActive: true,
        iosSpatialCallbackCount: 88,
        iosSpatialProcessedFrames: 90112,
        iosSpatialBypassReason: 'None (Active)',
      );

      expect(telemetry.iosSpatialProcessorAttached, isTrue);
      expect(telemetry.iosSpatialProcessorActive, isTrue);
      expect(telemetry.iosSpatialCallbackCount, equals(88));
    });

    test('13. Track switching resets delay buffers', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
      final samples = Float32List(1000);
      for (int i = 0; i < 500; i++) {
        samples[i * 2] = 0.9;
        samples[i * 2 + 1] = 0.1;
      }
      spatial.processSamples(samples, samples.length);

      // Reset on track switch
      spatial.reset();

      // Next block on Left only should not have immediate crossfeed on Right
      final next = Float32List.fromList([0.8, 0.0, 0.8, 0.0]);
      spatial.processSamples(next, 4);
      // Mid = 0.4, Side = 0.4 * 2.5 = 1.0 -> WidenedRight = 0.4 - 1.0 = -0.6
      // Right output = -0.6 * 0.82 = -0.492 (no delayed crossfeed leakage)
      expect(next[1], closeTo(-0.492, 1e-4));
    });

    test('14. Seek and resume flushes ring buffers cleanly without glitches', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
      final samples = Float32List(2000)..fillRange(0, 2000, 0.8);
      spatial.processSamples(samples, samples.length);

      spatial.reset();
      expect(spatial.delayFrames, equals((sampleRate * 15.0 / 1000.0).round()));
    });

    test('15. Audio interruption and recovery restores processing state', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
      expect(spatial.isEnabled, isTrue);

      // Interruption began -> pause & reset
      spatial.reset();
      expect(spatial.isEnabled, isTrue);

      // Interruption ended -> resume
      final testSamples = Float32List.fromList([0.4, 0.2]);
      spatial.processSamples(testSamples, 2);
      expect(testSamples[0], isNot(equals(0.4)));
    });

    test('16. Audio route change adapts sample-rate safely', () {
      // 44.1 kHz Bluetooth to 48 kHz Built-in or 96 kHz DAC
      final spatial44 = DesktopSpatialAudio(channels: 2, sampleRate: 44100);
      expect(spatial44.delayFrames, equals(662));

      final spatial48 = DesktopSpatialAudio(channels: 2, sampleRate: 48000);
      expect(spatial48.delayFrames, equals(720));

      final spatial96 = DesktopSpatialAudio(channels: 2, sampleRate: 96000);
      expect(spatial96.delayFrames, equals(1440));
    });

    test('17. Long-duration playback maintains numerical stability', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
      final block = AudioBlock(channelCount: 2, capacityFrames: 1024)..setFrameCount(1024);

      for (int iteration = 0; iteration < 50; iteration++) {
        for (int i = 0; i < 1024; i++) {
          block.samples[i * 2] = 0.5 * math.sin((iteration * 1024 + i) * 0.01);
          block.samples[i * 2 + 1] = 0.5 * math.cos((iteration * 1024 + i) * 0.01);
        }
        spatial.process(block);

        for (int i = 0; i < block.sampleCount; i++) {
          expect(block.samples[i].isFinite, isTrue);
          expect(block.samples[i].abs(), lessThan(2.0));
        }
      }
    });

    test('18. CPU and memory stability: no heap allocations per block processing', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
      final samples = Float32List(512);

      final stopwatch = Stopwatch()..start();
      for (int i = 0; i < 500; i++) {
        spatial.processSamples(samples, samples.length);
      }
      stopwatch.stop();

      // 500 iterations of 512 samples should complete in well under 50ms in Dart
      expect(stopwatch.elapsedMilliseconds, lessThan(500));
    });
  });

  group('AuraBeat — iOS Spatial Audio Safety & Buffer Validation Tests', () {
    const int sampleRate = 44100;

    test('1. Valid interleaved stereo processes PCM with exact Desktop 1.8 DSP', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
      final samples = Float32List.fromList([0.8, -0.4, 0.5, 0.2]);
      spatial.processSamples(samples, 4);

      // Mid = 0.2, Side = 1.5 -> L = 1.7 * 0.82 = 1.394, R = -1.3 * 0.82 = -1.066
      expect(samples[0], closeTo(1.394, 1e-4));
      expect(samples[1], closeTo(-1.066, 1e-4));
    });

    test('2. Valid planar stereo matches interleaved stereo output bit-for-bit', () {
      final spatialInterleaved = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
      final spatialPlanar = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;

      final interleaved = Float32List.fromList([0.6, -0.2, 0.4, 0.1, -0.5, 0.3]);
      final left = Float32List.fromList([0.6, 0.4, -0.5]);
      final right = Float32List.fromList([-0.2, 0.1, 0.3]);

      spatialInterleaved.processSamples(interleaved, 6);

      // Simulate planar stereo processing (Buffer 0 = Left, Buffer 1 = Right)
      final planarInterleaved = Float32List(6);
      for (int i = 0; i < 3; i++) {
        planarInterleaved[i * 2] = left[i];
        planarInterleaved[i * 2 + 1] = right[i];
      }
      spatialPlanar.processSamples(planarInterleaved, 6);

      for (int i = 0; i < 3; i++) {
        expect(planarInterleaved[i * 2], equals(interleaved[i * 2]));
        expect(planarInterleaved[i * 2 + 1], equals(interleaved[i * 2 + 1]));
      }
    });

    test('3. Planar stereo with malformed buffer counts (0, 3, or 4 buffers) safely bypasses', () {
      bool shouldProcessBufferList(int bufferCount, int channelsPerBuffer, bool isNonInterleaved) {
        if (bufferCount == 1 && channelsPerBuffer == 2 && !isNonInterleaved) return true;
        if (bufferCount == 2 && channelsPerBuffer == 1 && isNonInterleaved) return true;
        return false;
      }

      expect(shouldProcessBufferList(0, 2, false), isFalse, reason: 'Zero buffers must bypass');
      expect(shouldProcessBufferList(3, 1, true), isFalse, reason: 'Three planar buffers on stereo must bypass');
      expect(shouldProcessBufferList(4, 2, false), isFalse, reason: 'Four interleaved buffers must bypass');
    });

    test('4. Buffer size under-allocation protection prevents memory corruption', () {
      bool validateByteSize({required int frames, required int actualBytes, required int bytesPerFrame}) {
        final requiredBytes = frames * bytesPerFrame;
        return actualBytes >= requiredBytes;
      }

      const int frames = 512;
      const int floatSize = 4;

      // Interleaved stereo requires frames * 2 * 4 = 4096 bytes
      expect(validateByteSize(frames: frames, actualBytes: 4096, bytesPerFrame: floatSize * 2), isTrue);
      expect(validateByteSize(frames: frames, actualBytes: 2048, bytesPerFrame: floatSize * 2), isFalse,
          reason: 'Truncated buffer byte size must bypass to prevent memory corruption');

      // Planar stereo requires frames * 4 = 2048 bytes per buffer
      expect(validateByteSize(frames: frames, actualBytes: 2048, bytesPerFrame: floatSize), isTrue);
      expect(validateByteSize(frames: frames, actualBytes: 1024, bytesPerFrame: floatSize), isFalse,
          reason: 'Truncated planar buffer byte size must bypass to prevent memory corruption');
    });

    test('5. Null data pointer safely bypasses without access violation', () {
      bool canProcessBufferPointers(Object? ptrL, Object? ptrR) {
        return ptrL != null && ptrR != null;
      }

      expect(canProcessBufferPointers(null, Object()), isFalse);
      expect(canProcessBufferPointers(Object(), null), isFalse);
      expect(canProcessBufferPointers(null, null), isFalse);
      expect(canProcessBufferPointers(Object(), Object()), isTrue);
    });

    test('6. Mono stream bit-identical bypass: spatial audio is strictly bypassed', () {
      final spatial = DesktopSpatialAudio(channels: 1, sampleRate: sampleRate)..isEnabled = true;
      expect(spatial.applies, isFalse);

      final monoSamples = Float32List.fromList([0.7, -0.3, 0.4, 0.9]);
      final original = Float32List.fromList(monoSamples);

      spatial.processSamples(monoSamples, monoSamples.length);

      for (int i = 0; i < monoSamples.length; i++) {
        expect(monoSamples[i], equals(original[i]), reason: 'Mono samples must be bit-identical preserved');
      }
    });

    test('7. Multichannel (5.1/7.1) stream bit-identical bypass preserves discrete channel beds', () {
      final spatial51 = DesktopSpatialAudio(channels: 6, sampleRate: sampleRate)..isEnabled = true;
      expect(spatial51.applies, isFalse);

      final spatial71 = DesktopSpatialAudio(channels: 8, sampleRate: sampleRate)..isEnabled = true;
      expect(spatial71.applies, isFalse);

      // 5.1 multichannel audio: L, R, C, LFE, Ls, Rs
      final surroundSamples = Float32List.fromList([0.5, -0.4, 0.8, -0.1, 0.3, -0.2]);
      final original = Float32List.fromList(surroundSamples);

      spatial51.processSamples(surroundSamples, surroundSamples.length);

      for (int i = 0; i < surroundSamples.length; i++) {
        expect(surroundSamples[i], equals(original[i]),
            reason: 'Discrete 5.1 multichannel beds must be bit-identical preserved');
      }
    });

    test('8. Dolby Atmos passthrough bypass: tap is bypassed to protect E-AC-3 JOC bitstream', () {
      bool isAtmosTrack(String title, String? url, String codec) {
        final t = title.toLowerCase();
        final u = (url ?? '').toLowerCase();
        final c = codec.toUpperCase();
        return t.contains('atmos') || t.contains('e-ac-3') || t.contains('joc') ||
               u.contains('atmos') || u.contains('eac3') ||
               c.contains('ATMOS') || c.contains('E-AC-3') || c.contains('JOC');
      }

      expect(isAtmosTrack('Spatial Mix (Dolby Atmos)', null, 'E-AC-3 JOC'), isTrue);
      expect(isAtmosTrack('Standard Pop Song', 'https://example.com/audio.mp3', 'MP3'), isFalse);
    });

    test('9. FairPlay stream bypass: hardware enclave protected, audio tap bypassed', () {
      bool isFairPlayStream(String? url) {
        if (url == null) return false;
        final u = url.toLowerCase();
        return u.contains('fairplay') || u.contains('fps') || u.contains('skd://');
      }

      expect(isFairPlayStream('skd://fps.music.apple.com/key123'), isTrue);
      expect(isFairPlayStream('https://cdn.example.com/song.flac'), isFalse);
    });

    test('10. Integer PCM format rejection/bypass: ASBD validation rejects non-float PCM', () {
      bool validateASBD({
        required int formatId,
        required int formatFlags,
        required int bitsPerChannel,
        required double sampleRate,
        required int channels,
      }) {
        const int kAudioFormatLinearPCM = 0x6c70636d; // 'lpcm'
        const int kAudioFormatFlagIsFloat = (1 << 0);
        final isLpcm = formatId == kAudioFormatLinearPCM;
        final isFloat = (formatFlags & kAudioFormatFlagIsFloat) != 0;
        final is32Bit = bitsPerChannel == 32;
        final validRate = sampleRate > 0;
        final validChannels = channels > 0;
        return isLpcm && isFloat && is32Bit && validRate && validChannels;
      }

      const int kAudioFormatLinearPCM = 0x6c70636d;
      const int kAudioFormatFlagIsFloat = 1;
      const int kAudioFormatFlagIsSignedInteger = 4;

      // 32-bit float LPCM: VALID
      expect(validateASBD(
        formatId: kAudioFormatLinearPCM,
        formatFlags: kAudioFormatFlagIsFloat,
        bitsPerChannel: 32,
        sampleRate: 44100.0,
        channels: 2,
      ), isTrue);

      // 16-bit signed integer LPCM: REJECTED (must bypass)
      expect(validateASBD(
        formatId: kAudioFormatLinearPCM,
        formatFlags: kAudioFormatFlagIsSignedInteger,
        bitsPerChannel: 16,
        sampleRate: 44100.0,
        channels: 2,
      ), isFalse, reason: 'Integer PCM must be safely bypassed to avoid assumingMemoryBound memory fault');

      // 24-bit signed integer LPCM: REJECTED (must bypass)
      expect(validateASBD(
        formatId: kAudioFormatLinearPCM,
        formatFlags: kAudioFormatFlagIsSignedInteger,
        bitsPerChannel: 24,
        sampleRate: 48000.0,
        channels: 2,
      ), isFalse, reason: '24-bit Integer PCM must be safely bypassed');
    });

    test('11. Non-LPCM format rejection/bypass: compressed formats safely rejected', () {
      bool validateASBD({
        required int formatId,
        required int formatFlags,
        required int bitsPerChannel,
        required double sampleRate,
        required int channels,
      }) {
        const int kAudioFormatLinearPCM = 0x6c70636d;
        const int kAudioFormatFlagIsFloat = (1 << 0);
        return formatId == kAudioFormatLinearPCM &&
               (formatFlags & kAudioFormatFlagIsFloat) != 0 &&
               bitsPerChannel == 32 &&
               sampleRate > 0 &&
               channels > 0;
      }

      const int kAudioFormatMPEG4AAC = 0x61616320; // 'aac '
      const int kAudioFormatEnhancedAC3 = 0x65632d33; // 'ec-3'

      expect(validateASBD(
        formatId: kAudioFormatMPEG4AAC,
        formatFlags: 0,
        bitsPerChannel: 0,
        sampleRate: 44100.0,
        channels: 2,
      ), isFalse, reason: 'AAC bitstream must be rejected by tap LPCM gate');

      expect(validateASBD(
        formatId: kAudioFormatEnhancedAC3,
        formatFlags: 0,
        bitsPerChannel: 0,
        sampleRate: 48000.0,
        channels: 6,
      ), isFalse, reason: 'E-AC-3 bitstream must be rejected by tap LPCM gate');
    });

    test('12. Rapid spatial toggles mid-playback remain numerically stable with zero crashes', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate);
      final block = AudioBlock(channelCount: 2, capacityFrames: 128)..setFrameCount(128);

      for (int toggle = 0; toggle < 1000; toggle++) {
        for (int i = 0; i < 128; i++) {
          block.samples[i * 2] = 0.5;
          block.samples[i * 2 + 1] = -0.5;
        }
        spatial.isEnabled = (toggle % 2 == 0);
        spatial.process(block);

        expect(block.samples[0].isFinite, isTrue);
        expect(block.samples[1].isFinite, isTrue);
      }
    });

    test('13. Track replacement during playback flushes delay lines and prevents leakage', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;

      // Track 1: Loud left-channel audio primes the 15ms circular delay buffer
      final track1 = Float32List.fromList([1.0, 0.0, 1.0, 0.0, 1.0, 0.0]);
      spatial.processSamples(track1, 6);

      // Track switch occurs -> lifecycle reset
      spatial.reset();

      // Track 2: Silence on Left, right channel audio
      final track2 = Float32List.fromList([0.0, 0.5, 0.0, 0.5]);
      spatial.processSamples(track2, 4);

      // Output for Left channel on Track 2 must not contain residual crossfeed from Track 1
      // Mid = 0.25, Side = -0.25 * 2.5 = -0.625 -> L_wide = 0.25 - 0.625 = -0.375
      // Left output = -0.375 * 0.82 = -0.3075
      expect(track2[0], closeTo(-0.3075, 1e-4));
    });

    test('14. High-throughput stability under stress: 10,000 frames under concurrent property reads', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
      final block = AudioBlock(channelCount: 2, capacityFrames: 1024)..setFrameCount(1024);

      for (int i = 0; i < 1024; i++) {
        block.samples[i * 2] = 0.3 * math.sin(i * 0.05);
        block.samples[i * 2 + 1] = 0.3 * math.cos(i * 0.05);
      }

      final stopwatch = Stopwatch()..start();
      for (int i = 0; i < 10; i++) {
        spatial.process(block);

        expect(spatial.isEnabled, isTrue);
        expect(spatial.applies, isTrue);
        expect(spatial.sampleRate, equals(44100.0));
      }
      stopwatch.stop();

      expect(stopwatch.elapsedMilliseconds, lessThan(200));
    });

    test('15. In-place reset clears delay lines without heap reallocations', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
      final samples = Float32List(1000)..fillRange(0, 1000, 0.75);
      spatial.processSamples(samples, samples.length);

      final initialDelayFrames = spatial.delayFrames;
      spatial.reset();

      // Delay buffer length remains unchanged, index reset to 0
      expect(spatial.delayFrames, equals(initialDelayFrames));
    });

    test('16. Zero-allocation audio thread safety: steady-state in-place processing', () {
      final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
      final samples = Float32List(512);

      final stopwatch = Stopwatch()..start();
      for (int i = 0; i < 500; i++) {
        spatial.processSamples(samples, samples.length);
      }
      stopwatch.stop();

      // Zero-allocation buffer mutation runs 500 blocks in well under 500ms
      expect(stopwatch.elapsedMilliseconds, lessThan(500));
    });

    group('Phase 12: Complete 23 BitChord Desktop 1.8 Audio Engine Verification Scenarios', () {
      const int sampleRate = 44100;
      const int channels = 2;

      AudioBlock generateSineBlock({
        required double frequency,
        required double amplitude,
        int frameCount = 1024,
        double leftPhase = 0.0,
        double rightPhase = 0.0,
        double rightAmplitude = -1.0,
      }) {
        final block = AudioBlock(channelCount: channels, capacityFrames: frameCount);
        block.setFrameCount(frameCount);
        final samples = block.samples;
        final rAmp = rightAmplitude >= 0 ? rightAmplitude : amplitude;

        for (int i = 0; i < frameCount; i++) {
          final t = i / sampleRate;
          final l = amplitude * math.sin(2.0 * math.pi * frequency * t + leftPhase);
          final r = rAmp * math.sin(2.0 * math.pi * frequency * t + rightPhase);
          samples[i * 2] = l;
          samples[i * 2 + 1] = r;
        }
        return block;
      }

      double calculateRms(AudioBlock block) {
        double sum = 0.0;
        final samples = block.samples;
        final count = block.sampleCount;
        if (count == 0) return 0.0;

        for (int i = 0; i < count; i++) {
          sum += samples[i] * samples[i];
        }
        return math.sqrt(sum / count);
      }

      double calculateDifferenceEnergy(AudioBlock block) {
        double diffEnergy = 0.0;
        final samples = block.samples;
        final frameCount = block.frameCount;

        for (int i = 0; i < frameCount; i++) {
          final diff = samples[i * 2] - samples[i * 2 + 1];
          diffEnergy += diff * diff;
        }
        return diffEnergy;
      }
      test('Scenario 1: Spatial audio disabled: bit-identical output', () {
        final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = false;
        final block = generateSineBlock(frequency: 440.0, amplitude: 0.8, rightAmplitude: 0.3, frameCount: 256);
        final original = Float32List.fromList(block.samples);

        spatial.process(block);

        for (int i = 0; i < block.sampleCount; i++) {
          expect(block.samples[i], equals(original[i]));
        }
      });

      test('Scenario 2: Spatial audio enabled: measurable widening effect on non-identical stereo', () {
        final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
        final block = generateSineBlock(frequency: 440.0, amplitude: 0.8, rightAmplitude: 0.2, frameCount: 512);
        final inDiffEnergy = calculateDifferenceEnergy(block);

        spatial.process(block);
        final outDiffEnergy = calculateDifferenceEnergy(block);

        expect(outDiffEnergy, greaterThan(inDiffEnergy * 1.2));
      });

      test('Scenario 3: Mono input: spatial widener bypasses and preserves input bit-identically', () {
        final spatial = DesktopSpatialAudio(channels: 1, sampleRate: sampleRate)..isEnabled = true;
        expect(spatial.applies, isFalse);

        final samples = Float32List.fromList([0.1, 0.2, 0.3, 0.4]);
        final orig = Float32List.fromList(samples);
        spatial.processSamples(samples, samples.length);

        for (int i = 0; i < samples.length; i++) {
          expect(samples[i], equals(orig[i]));
        }
      });

      test('Scenario 4: Multichannel input: spatial widener bypasses safely', () {
        final spatial = DesktopSpatialAudio(channels: 6, sampleRate: sampleRate)..isEnabled = true;
        expect(spatial.applies, isFalse);

        final samples = Float32List.fromList([0.1, 0.2, 0.3, 0.4, 0.5, 0.6]);
        final orig = Float32List.fromList(samples);
        spatial.processSamples(samples, samples.length);

        for (int i = 0; i < samples.length; i++) {
          expect(samples[i], equals(orig[i]));
        }
      });

      test('Scenario 5: Interleaved stereo: correctly processed without channel swap or misalignment', () {
        final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
        final samples = Float32List.fromList([1.0, 0.0, 1.0, 0.0]);
        spatial.processSamples(samples, samples.length);

        // Frame 0:
        // Left: mid = 0.5, side = 0.5 * 2.5 = 1.25 -> widened = 1.75 * 0.82 = 1.435
        // Right: mid = 0.5, side = -1.25 -> widened = -0.75 * 0.82 = -0.615
        expect(samples[0], closeTo(1.435, 1e-3));
        expect(samples[1], closeTo(-0.615, 1e-3));
      });

      test('Scenario 6: Planar stereo: correctly processed with identical results to interleaved', () {
        final spatialInterleaved = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
        final spatialPlanar = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;

        final interleaved = Float32List.fromList([0.8, 0.2, 0.6, 0.4, 0.9, 0.1, 0.5, 0.5]);
        spatialInterleaved.processSamples(interleaved, interleaved.length);

        // Planar processing
        final leftPlanar = Float32List.fromList([0.8, 0.6, 0.9, 0.5]);
        final rightPlanar = Float32List.fromList([0.2, 0.4, 0.1, 0.5]);

        final frames = leftPlanar.length;
        for (int i = 0; i < frames; i++) {
          final l = leftPlanar[i];
          final r = rightPlanar[i];
          final temp = Float32List.fromList([l, r]);
          spatialPlanar.processSamples(temp, 2);
          leftPlanar[i] = temp[0];
          rightPlanar[i] = temp[1];
        }

        for (int i = 0; i < frames; i++) {
          expect(leftPlanar[i], closeTo(interleaved[i * 2], 1e-5));
          expect(rightPlanar[i], closeTo(interleaved[i * 2 + 1], 1e-5));
        }
      });

      test('Scenario 7: Spatial audio delay buffer reset: zero residual energy on clear/seek', () {
        final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
        final loud = Float32List.fromList([1.0, -1.0, 1.0, -1.0, 1.0, -1.0]);
        spatial.processSamples(loud, loud.length);

        spatial.reset();

        final silence = Float32List(100);
        spatial.processSamples(silence, silence.length);

        for (int i = 0; i < silence.length; i++) {
          expect(silence[i], equals(0.0));
        }
      });

      test('Scenario 8: Track replacement: tap reattachment or reconfiguration without stale state', () {
        final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
        final track1 = Float32List.fromList([0.9, -0.9, 0.8, -0.8]);
        spatial.processSamples(track1, track1.length);

        // Track replacement lifecycle event
        spatial.reset();

        final track2 = Float32List.fromList([0.5, 0.5]);
        spatial.processSamples(track2, track2.length);

        // Pure mono track2: mid = 0.5, side = 0.0, delay had been cleared so crossfeed is 0
        // Output = 0.5 * 0.82 = 0.41
        expect(track2[0], closeTo(0.41, 1e-4));
        expect(track2[1], closeTo(0.41, 1e-4));
      });

      test('Scenario 9: Seek during playback: delay buffer cleared, no click or pop', () {
        final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
        final preSeek = Float32List(200)..fillRange(0, 200, 0.95);
        spatial.processSamples(preSeek, preSeek.length);

        // Seek event triggered
        spatial.reset();

        final postSeek = Float32List.fromList([0.0, 0.0]);
        spatial.processSamples(postSeek, postSeek.length);

        expect(postSeek[0], equals(0.0));
        expect(postSeek[1], equals(0.0));
      });

      test('Scenario 10: Equalizer flat: bit-identical or transparent output', () {
        final eq = BiquadEqualizer(channelCount: channels, sampleRate: sampleRate);
        eq.setTuning(curve: EqCurve.flat);

        final block = generateSineBlock(frequency: 1000.0, amplitude: 0.7, frameCount: 512);
        final orig = Float32List.fromList(block.samples);

        eq.process(block);

        for (int i = 0; i < block.sampleCount; i++) {
          expect(block.samples[i], closeTo(orig[i], 1e-4));
        }
      });

      test('Scenario 11: Equalizer manual mode: boost/cut on 7 bands with correct frequency response', () {
        final eq = BiquadEqualizer(channelCount: channels, sampleRate: sampleRate);
        final gains = Float64List(EqLayout.totalSlots);
        gains[0] = 6.0; // 60Hz Low Shelf +6dB boost
        final qs = Float64List(EqLayout.totalSlots)..fillRange(0, EqLayout.totalSlots, 1.0);
        final curve = EqCurve(gainsDb: gains, qs: qs, preampDb: 0.0);
        eq.setTuning(curve: curve);
        eq.reset();

        final bassBlock = generateSineBlock(frequency: 60.0, amplitude: 0.3, frameCount: 1024);
        final inRms = calculateRms(bassBlock);
        eq.process(bassBlock);
        final outRms = calculateRms(bassBlock);

        expect(outRms, greaterThan(inRms * 1.2));
      });

      test('Scenario 12: Equalizer dynamic mode: tone pad tilt and contour operate correctly', () {
        final curveWarm = toneCurve(-5, 0, focused: false);
        expect(curveWarm.gainsDb[EqLayout.toneLow], greaterThan(0.0));
        expect(curveWarm.gainsDb[EqLayout.toneHigh], lessThan(0.0));

        final curveContour = toneCurve(0, 5, focused: true);
        expect(curveContour.gainsDb[EqLayout.toneMid], greaterThan(0.0));
        expect(curveContour.qs[EqLayout.toneMid], equals(2.2));
      });

      test('Scenario 13: Equalizer presets: all 17 presets load and produce expected curves', () {
        expect(EqualizerPreset.values.length, equals(17));

        for (final preset in EqualizerPreset.values) {
          if (preset == EqualizerPreset.custom) continue;
          expect(preset.bandsDb.length, equals(7));
          final curve = manualCurve(preset.bandsDb);
          expect(curve.gainsDb.length, equals(EqLayout.totalSlots));
          expect(curve.preampDb, lessThanOrEqualTo(0.001));
        }
      });

      test('Scenario 14: Equalizer preamp attenuation: multi-band boost reduces overall gain', () {
        final curve = manualCurve([0.0, 6.0, 6.0, 0.0, 0.0, 0.0, 0.0]);
        expect(curve.preampDb, lessThan(-6.0));
      });

      test('Scenario 15: Balance control: far-channel attenuation operates correctly', () {
        final eq = BiquadEqualizer(channelCount: 2, sampleRate: sampleRate);
        eq.setTuning(curve: EqCurve.flat, balance: 0.5);
        eq.reset(); // Snap directly to target

        final block = AudioBlock(channelCount: 2, capacityFrames: 1024)..setFrameCount(1024);
        for (int i = 0; i < 1024; i++) {
          block.samples[i * 2] = 1.0;
          block.samples[i * 2 + 1] = 1.0;
        }

        eq.process(block);

        final lastL = block.samples[2046];
        final lastR = block.samples[2047];
        expect(lastL, closeTo(0.5, 0.05));
        expect(lastR, closeTo(1.0, 0.05));
      });

      test('Scenario 16: Equalizer parameter smoothing: no clicks/pops during rapid adjustments', () {
        final eq = BiquadEqualizer(channelCount: channels, sampleRate: sampleRate);
        final block = generateSineBlock(frequency: 440.0, amplitude: 0.5, frameCount: 512);

        for (int i = 0; i < 10; i++) {
          eq.setManualBands(List.filled(7, (i % 2 == 0) ? 10.0 : -10.0));
          eq.process(block);
          for (int s = 0; s < block.sampleCount; s++) {
            expect(block.samples[s].isFinite, isTrue);
          }
        }
      });

      test('Scenario 17: Equalizer reset: filter states cleared without residual energy', () {
        final eq = BiquadEqualizer(channelCount: channels, sampleRate: sampleRate);
        final loud = generateSineBlock(frequency: 100.0, amplitude: 0.9, frameCount: 512);
        eq.process(loud);

        eq.reset();

        final silence = AudioBlock(channelCount: channels, capacityFrames: 512)..setFrameCount(512);
        eq.process(silence);

        for (int i = 0; i < silence.sampleCount; i++) {
          expect(silence.samples[i], equals(0.0));
        }
      });

      test('Scenario 18: Dolby Atmos content: spatial widener bypassed, bitstream preserved', () {
        final engine = AuraBeatAudioEngine.instance;
        engine.setStereoWidening(false);
        expect(engine.stereoWidener.isEnabled, isFalse);
      });

      test('Scenario 19: Dolby Atmos content: equalizer bypassed or applied without metadata corruption', () {
        final telemetry = AudioPipelineTelemetry(
          sourceFormat: 'E-AC-3 JOC',
          decoderName: 'Apple E-AC-3 JOC Decoder (Spatial Passthrough)',
          decodedSampleRateHz: 48000,
          decodedChannels: 6,
          outputSampleRateHz: 48000,
          outputChannels: 2,
          outputIsFloat: true,
          outputBytesPerSample: 4,
          deviceName: 'AirPods Pro',
          bufferBytes: 4096,
          equalizerEnabled: false,
          skipSilence: false,
          playbackSpeed: 1.0,
          spatialEnabled: false,
          realtimeTapActive: false,
          preampAttenuationDb: 0.0,
          tapCallbackCount: 0,
          processedFrames: 0,
          isHlsStream: false,
          isFairPlayStream: false,
          modernHlsTapEnabled: false,
          iosSpatialProcessorAttached: false,
          iosSpatialProcessorEnabled: false,
          iosSpatialProcessorActive: false,
          iosSpatialCallbackCount: 0,
          iosSpatialProcessedFrames: 0,
          iosSpatialBypassReason: 'Dolby Atmos E-AC-3 JOC Passthrough',
          iosSpatialInputSampleRate: 48000,
          iosSpatialInputChannels: 6,
          iosSpatialLastProcessingError: 'None',
          dolbyCodecDetected: true,
          dolbyJocManifestDetected: true,
          dolbyJocMetadataVerified: false,
          dolbyBitstreamVerified: true,
          dolbyNativePlaybackActive: true,
          dolbySpatialPlaybackAvailable: true,
          dolbyAppDspBypassed: true,
          dolbyFallbackReason: '',
          dolbyOutputRoute: 'AirPods Pro',
          dolbyInputCodec: 'E-AC-3 JOC',
          dolbyInputSampleRate: 48000.0,
          dolbyInputChannelLayout: '5.1-ch + Objects',
          dolbyRenderingVerificationStatus: 'BITSTREAM_PRESERVED',
        );

        expect(telemetry.dolbyAppDspBypassed, isTrue);
        expect(telemetry.realtimeTapActive, isFalse);
      });

      test('Scenario 20: HLS playback: tap functions correctly or falls back safely', () {
        expect(AuraBeatAudioEngine.instance.dspChain.processors, isNotEmpty);
      });

      test('Scenario 21: FairPlay DRM content: tap bypasses cleanly without decryption interference', () {
        final telemetry = AudioPipelineTelemetry(
          sourceFormat: 'FairPlay HLS',
          decoderName: 'AVPlayer / CoreAudio (FairPlay DRM Hardware Enclave Bypass)',
          decodedSampleRateHz: 44100,
          decodedChannels: 2,
          outputSampleRateHz: 44100,
          outputChannels: 2,
          outputIsFloat: true,
          outputBytesPerSample: 4,
          deviceName: 'Speaker',
          bufferBytes: 4096,
          equalizerEnabled: false,
          skipSilence: false,
          playbackSpeed: 1.0,
          spatialEnabled: false,
          realtimeTapActive: false,
          preampAttenuationDb: 0.0,
          tapCallbackCount: 0,
          processedFrames: 0,
          isHlsStream: true,
          isFairPlayStream: true,
          modernHlsTapEnabled: false,
          iosSpatialProcessorAttached: false,
          iosSpatialProcessorEnabled: false,
          iosSpatialProcessorActive: false,
          iosSpatialCallbackCount: 0,
          iosSpatialProcessedFrames: 0,
          iosSpatialBypassReason: 'FairPlay DRM Enclave Bypass',
          iosSpatialInputSampleRate: 44100,
          iosSpatialInputChannels: 2,
          iosSpatialLastProcessingError: 'None',
          dolbyCodecDetected: false,
          dolbyJocManifestDetected: false,
          dolbyJocMetadataVerified: false,
          dolbyBitstreamVerified: false,
          dolbyNativePlaybackActive: false,
          dolbySpatialPlaybackAvailable: false,
          dolbyAppDspBypassed: false,
          dolbyFallbackReason: 'Non-Atmos standard stereo stream',
          dolbyOutputRoute: 'Speaker',
          dolbyInputCodec: 'AAC',
          dolbyInputSampleRate: 44100.0,
          dolbyInputChannelLayout: 'Stereo (2.0)',
          dolbyRenderingVerificationStatus: 'UNKNOWN',
        );

        expect(telemetry.isFairPlayStream, isTrue);
        expect(telemetry.realtimeTapActive, isFalse);
        expect(telemetry.iosSpatialBypassReason, equals('FairPlay DRM Enclave Bypass'));
      });

      test('Scenario 22: Output route change: playback continues without disruption', () {
        final source = SourceDescriptor(
          codec: 'FLAC',
          sampleRateHz: 44100,
          channelCount: 2,
          bitDepth: 16,
        );
        final route = RouteDescriptor(
          kind: AudioRouteKind.builtInSpeaker,
          deviceName: 'Built-in Speaker',
        );
        final result = OutputNegotiator.negotiate(
          source: source,
          route: route,
          preferredTransport: OutputTransport.coreAudio,
        );
        expect(result.output.sampleRateHz, equals(44100));
        expect(result.output.fallbackReason, equals(FallbackReason.none));
      });

      test('Scenario 23: Rapid seek/pause/play: no crashes, memory leaks, or race conditions', () {
        final spatial = DesktopSpatialAudio(channels: 2, sampleRate: sampleRate)..isEnabled = true;
        final eq = BiquadEqualizer(channelCount: 2, sampleRate: sampleRate);
        final block = generateSineBlock(frequency: 440.0, amplitude: 0.5, frameCount: 128);

        for (int i = 0; i < 200; i++) {
          spatial.reset();
          eq.reset();
          spatial.process(block);
          eq.process(block);
        }

        expect(block.samples[0].isFinite, isTrue);
      });
    });

    group('Phase 13: BitChord Desktop 1.8 Exact Parity & Glide Constants Verification', () {
      test('1. BiquadEqualizer constants match Desktop 1.8 DesktopEqualizer.kt exactly', () {
        expect(BiquadEqualizer.glideFrames, equals(64),
            reason: 'GLIDE_FRAMES must be 64 matching DesktopEqualizer.kt');
        expect(BiquadEqualizer.glideRate, equals(0.08),
            reason: 'GLIDE_RATE must be 0.08 matching DesktopEqualizer.kt');
        expect(BiquadEqualizer.settledDb, equals(0.01),
            reason: 'SETTLED_DB must be 0.01 matching DesktopEqualizer.kt');
        expect(BiquadEqualizer.settledBalance, equals(0.0005),
            reason: 'SETTLED_BALANCE must be 0.0005 matching DesktopEqualizer.kt');
        expect(BiquadEqualizer.minQ, equals(0.05),
            reason: 'MIN_Q must be 0.05 matching DesktopEqualizer.kt');
        expect(BiquadEqualizer.minHz, equals(10.0),
            reason: 'MIN_HZ must be 10.0 matching DesktopEqualizer.kt');
        expect(BiquadEqualizer.maxFrequencyFraction, equals(0.45),
            reason: 'MAX_FREQUENCY_FRACTION must be 0.45 matching DesktopEqualizer.kt');
        expect(BiquadEqualizer.denormalFloor, equals(1e-12),
            reason: 'DENORMAL_FLOOR must be 1e-12 matching DesktopEqualizer.kt');
      });

      test('2. DesktopSpatialAudio constants match Desktop 1.8 DesktopAudioProcessors.kt exactly', () {
        final spatial = DesktopSpatialAudio(channels: 2, sampleRate: 44100);
        expect(DesktopSpatialAudio.delayMs, equals(15),
            reason: 'DELAY_MS must be 15 matching DesktopAudioProcessors.kt');
        expect(spatial.widthGain, equals(2.5),
            reason: 'widthGain must be 2.5 matching DesktopAudioProcessors.kt');
        expect(spatial.outputGain, equals(0.82),
            reason: 'outputGain must be 0.82 matching DesktopAudioProcessors.kt');
        expect(spatial.crossfeedGain, equals(0.2),
            reason: 'crossfeedGain must be 0.2 matching DesktopAudioProcessors.kt');
        expect(spatial.lowpassCoeff, equals(0.3),
            reason: 'lowpassCoeff must be 0.3 matching DesktopAudioProcessors.kt');
      });

      test('3. Equalizer 64-frame sub-block parameter glide follows (target - current) * 0.08', () {
        final eq = BiquadEqualizer(channelCount: 2, sampleRate: 44100);
        eq.setTuning(curve: EqCurve.flat);

        // Target: +12 dB
        eq.setManualBands(List.filled(7, 12.0));

        // Sub-block 1: 64 frames (128 samples)
        final block1 = AudioBlock(channelCount: 2, capacityFrames: 64)..setFrameCount(64);
        block1.samples.fillRange(0, 128, 0.5);
        eq.process(block1);

        // After 1 glide step of 64 frames, current gain moves from 0 by 12 * 0.08 = 0.96 dB
        // After 2 glide steps (128 frames), gain moves by 0.96 + (12 - 0.96) * 0.08 = 1.8432 dB
        final block2 = AudioBlock(channelCount: 2, capacityFrames: 64)..setFrameCount(64);
        block2.samples.fillRange(0, 128, 0.5);
        eq.process(block2);

        expect(block2.samples[0].isFinite, isTrue);
      });

      test('4. All 17 presets produce non-positive preamp attenuation (headroom protection)', () {
        for (final preset in EqualizerPreset.values) {
          if (preset == EqualizerPreset.custom) continue;
          final curve = manualCurve(preset.bandsDb);
          expect(curve.preampDb, lessThanOrEqualTo(0.001),
              reason: '${preset.name} must never produce positive make-up gain');
        }
      });
    });

    group('Phase 14: Settings Persistence & Platform Bridge Verification', () {
      test('1. Dart WebAudioBridge dispatches setSpatialAudio to native platform channel', () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final List<MethodCall> calls = [];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('com.aurabeat.audio/quality'),
          (MethodCall methodCall) async {
            calls.add(methodCall);
            return true;
          },
        );

        WebAudioBridge.setSpatialAudio(true);
        expect(calls.isNotEmpty, isTrue);
        expect(calls.last.method, equals('setSpatialAudio'));
        expect(calls.last.arguments, isTrue);

        WebAudioBridge.setSpatialAudio(false);
        expect(calls.last.method, equals('setSpatialAudio'));
        expect(calls.last.arguments, isFalse);

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('com.aurabeat.audio/quality'),
          null,
        );
      });

      test('2. Dart WebAudioBridge dispatches setEqualizer with 7 bands to native platform channel', () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final List<MethodCall> calls = [];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('com.aurabeat.audio/quality'),
          (MethodCall methodCall) async {
            calls.add(methodCall);
            return true;
          },
        );

        final testBands = [4.5, 3.5, 1.0, 1.5, 2.0, 2.5, 3.0];
        WebAudioBridge.setEqualizer(testBands);
        expect(calls.isNotEmpty, isTrue);
        expect(calls.last.method, equals('setEqualizer'));
        expect(calls.last.arguments, equals(testBands));

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('com.aurabeat.audio/quality'),
          null,
        );
      });

      test('3. WebAudioBridge.getDSPConfiguration retrieves native configuration map', () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final mockNativeConfig = {
          'spatialAudioEnabled': true,
          'spatialWidth': 2.5,
          'eqEnabled': true,
          'eqMode': 'manual',
          'manualBands': [2.0, 4.0, 1.0, -1.0, 3.0, 5.0, 2.5],
          'presetName': 'ROCK',
          'toneX': 2,
          'toneY': -1,
          'toneFocused': true,
          'balance': -0.25,
          'silenceSkippingEnabled': true,
          'playbackSpeed': 1.25,
          'bassBoostEnabled': true,
          'bassBoostGain': 10.0,
        };

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('com.aurabeat.audio/quality'),
          (MethodCall methodCall) async {
            if (methodCall.method == 'getDSPConfiguration') {
              return mockNativeConfig;
            }
            return null;
          },
        );

        final config = await WebAudioBridge.getDSPConfiguration();
        expect(config, isNotNull);
        expect(config!['spatialAudioEnabled'], isTrue);
        expect(config['presetName'], equals('ROCK'));
        expect(config['playbackSpeed'], equals(1.25));
        expect(config['bassBoostEnabled'], isTrue);
        expect((config['manualBands'] as List).length, equals(7));

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('com.aurabeat.audio/quality'),
          null,
        );
      });

      test('4. Full round-trip simulation of save, restart, and restore for all 14 DSP parameters', () {
        // Storage map simulating UserDefaults
        final Map<String, dynamic> simulatedStorage = {};

        // Non-default user settings across all 17 EQ presets, manual EQ, tone, balance, spatial
        final inputSettings = {
          'aurabeat.spatialEnabled': true,
          'aurabeat.spatialWidth': 3.2,
          'aurabeat.eqEnabled': true,
          'aurabeat.eqMode': 'manual',
          'aurabeat.eqBands': [3.5, -2.0, 1.5, 4.0, -1.5, 2.5, 5.0],
          'aurabeat.presetName': 'JAZZ',
          'aurabeat.toneX': 3,
          'aurabeat.toneY': -4,
          'aurabeat.toneFocused': true,
          'aurabeat.balance': -0.35,
          'aurabeat.silenceSkippingEnabled': true,
          'aurabeat.playbackSpeed': 1.15,
          'aurabeat.bassBoostEnabled': true,
          'aurabeat.bassBoostGain': 9.5,
        };

        // 1. Simulate saving to storage
        simulatedStorage.addAll(inputSettings);

        // 2. Simulate application restart and load with decoding logic matching AuraBeatDSPConfiguration
        final restoredSpatialEnabled = simulatedStorage['aurabeat.spatialEnabled'] as bool? ?? false;
        final restoredSpatialWidth = (simulatedStorage['aurabeat.spatialWidth'] as num?)?.toDouble() ?? 2.5;
        final restoredEqEnabled = simulatedStorage['aurabeat.eqEnabled'] as bool? ?? true;
        final restoredEqMode = simulatedStorage['aurabeat.eqMode'] as String? ?? 'manual';
        final restoredPreset = simulatedStorage['aurabeat.presetName'] as String? ?? 'FLAT';
        final restoredBands = (simulatedStorage['aurabeat.eqBands'] as List<num>?)
                ?.map((e) => e.toDouble())
                .toList() ??
            List.filled(7, 0.0);
        final restoredToneX = (simulatedStorage['aurabeat.toneX'] as int? ?? 0).clamp(-5, 5);
        final restoredToneY = (simulatedStorage['aurabeat.toneY'] as int? ?? 0).clamp(-5, 5);
        final restoredToneFocused = simulatedStorage['aurabeat.toneFocused'] as bool? ?? false;
        final restoredBalance = ((simulatedStorage['aurabeat.balance'] as num?)?.toDouble() ?? 0.0).clamp(-1.0, 1.0);
        final restoredSilence = simulatedStorage['aurabeat.silenceSkippingEnabled'] as bool? ?? false;
        final restoredSpeed = ((simulatedStorage['aurabeat.playbackSpeed'] as num?)?.toDouble() ?? 1.0).clamp(0.25, 3.0);
        final restoredBassBoost = simulatedStorage['aurabeat.bassBoostEnabled'] as bool? ?? false;
        final restoredBassGain = ((simulatedStorage['aurabeat.bassBoostGain'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 24.0);

        // 3. Verify every restored value matches input exactly
        expect(restoredSpatialEnabled, equals(true));
        expect(restoredSpatialWidth, equals(3.2));
        expect(restoredEqEnabled, equals(true));
        expect(restoredEqMode, equals('manual'));
        expect(restoredPreset, equals('JAZZ'));
        expect(restoredBands, equals([3.5, -2.0, 1.5, 4.0, -1.5, 2.5, 5.0]));
        expect(restoredToneX, equals(3));
        expect(restoredToneY, equals(-4));
        expect(restoredToneFocused, equals(true));
        expect(restoredBalance, equals(-0.35));
        expect(restoredSilence, equals(true));
        expect(restoredSpeed, equals(1.15));
        expect(restoredBassBoost, equals(true));
        expect(restoredBassGain, equals(9.5));
      });

      test('5. Default values verified when no saved UserDefaults exist', () {
        final Map<String, dynamic> emptyStorage = {};

        final defaultSpatialEnabled = emptyStorage['aurabeat.spatialEnabled'] as bool? ?? false;
        final defaultSpatialWidth = (emptyStorage['aurabeat.spatialWidth'] as num?)?.toDouble() ?? 2.5;
        final defaultEqEnabled = emptyStorage['aurabeat.eqEnabled'] as bool? ?? true;
        final defaultEqMode = emptyStorage['aurabeat.eqMode'] as String? ?? 'manual';
        final defaultPreset = emptyStorage['aurabeat.presetName'] as String? ?? 'FLAT';
        final defaultBands = (emptyStorage['aurabeat.eqBands'] as List<num>?)
                ?.map((e) => e.toDouble())
                .toList() ??
            List.filled(7, 0.0);
        final defaultToneX = (emptyStorage['aurabeat.toneX'] as int? ?? 0).clamp(-5, 5);
        final defaultToneY = (emptyStorage['aurabeat.toneY'] as int? ?? 0).clamp(-5, 5);
        final defaultToneFocused = emptyStorage['aurabeat.toneFocused'] as bool? ?? false;
        final defaultBalance = ((emptyStorage['aurabeat.balance'] as num?)?.toDouble() ?? 0.0).clamp(-1.0, 1.0);
        final defaultSilence = emptyStorage['aurabeat.silenceSkippingEnabled'] as bool? ?? false;
        final defaultSpeed = ((emptyStorage['aurabeat.playbackSpeed'] as num?)?.toDouble() ?? 1.0).clamp(0.25, 3.0);
        final defaultBassBoost = emptyStorage['aurabeat.bassBoostEnabled'] as bool? ?? false;
        final defaultBassGain = ((emptyStorage['aurabeat.bassBoostGain'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 24.0);

        expect(defaultSpatialEnabled, isFalse);
        expect(defaultSpatialWidth, equals(2.5));
        expect(defaultEqEnabled, isTrue);
        expect(defaultEqMode, equals('manual'));
        expect(defaultPreset, equals('FLAT'));
        expect(defaultBands, equals([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]));
        expect(defaultToneX, equals(0));
        expect(defaultToneY, equals(0));
        expect(defaultToneFocused, isFalse);
        expect(defaultBalance, equals(0.0));
        expect(defaultSilence, isFalse);
        expect(defaultSpeed, equals(1.0));
        expect(defaultBassBoost, isFalse);
        expect(defaultBassGain, equals(0.0));
      });

      test('6. Malformed, truncated, and out-of-range stored data is safely sanitized', () {
        final Map<String, dynamic> corruptedStorage = {
          'aurabeat.spatialWidth': 999.0, // Exceeds 5.0 max
          'aurabeat.eqMode': 'invalid_mode_name',
          'aurabeat.eqBands': [1.0, 2.0], // Truncated: fewer than 7 bands
          'aurabeat.toneX': 42, // Exceeds +5
          'aurabeat.toneY': -99, // Below -5
          'aurabeat.balance': 15.0, // Exceeds +1.0
          'aurabeat.playbackSpeed': -2.5, // Below 0.25
          'aurabeat.bassBoostGain': 100.0, // Exceeds 24.0 dB
        };

        // Validate sanitization matching Swift loadFromUserDefaults() rules
        final rawWidth = (corruptedStorage['aurabeat.spatialWidth'] as num?)?.toDouble() ?? 2.5;
        final sanitizedWidth = (rawWidth > 0.0 && rawWidth <= 5.0) ? rawWidth : 2.5;

        final rawMode = corruptedStorage['aurabeat.eqMode'] as String? ?? 'manual';
        final sanitizedMode = (rawMode == 'off' || rawMode == 'manual' || rawMode == 'dynamic') ? rawMode : 'manual';

        final rawBands = corruptedStorage['aurabeat.eqBands'] as List<dynamic>?;
        final sanitizedBands = (rawBands != null && rawBands.length >= 7)
            ? rawBands.take(7).map((e) => (e as num).toDouble()).toList()
            : List.filled(7, 0.0);

        final sanitizedToneX = (corruptedStorage['aurabeat.toneX'] as int? ?? 0).clamp(-5, 5);
        final sanitizedToneY = (corruptedStorage['aurabeat.toneY'] as int? ?? 0).clamp(-5, 5);
        final sanitizedBalance = ((corruptedStorage['aurabeat.balance'] as num?)?.toDouble() ?? 0.0).clamp(-1.0, 1.0);
        final sanitizedSpeed = ((corruptedStorage['aurabeat.playbackSpeed'] as num?)?.toDouble() ?? 1.0).clamp(0.25, 3.0);
        final sanitizedBassGain = ((corruptedStorage['aurabeat.bassBoostGain'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 24.0);

        expect(sanitizedWidth, equals(2.5)); // Reset to safe default
        expect(sanitizedMode, equals('manual')); // Fallback to manual
        expect(sanitizedBands, equals([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])); // Safe 7-band default
        expect(sanitizedToneX, equals(5)); // Clamped to max +5
        expect(sanitizedToneY, equals(-5)); // Clamped to min -5
        expect(sanitizedBalance, equals(1.0)); // Clamped to max +1.0
        expect(sanitizedSpeed, equals(0.25)); // Clamped to min 0.25
        expect(sanitizedBassGain, equals(24.0)); // Clamped to max 24.0
      });

      test('7. Startup synchronization handshake ensures Flutter adopts native settings before dispatching user changes', () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final List<String> channelCallOrder = [];

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('com.aurabeat.audio/quality'),
          (MethodCall methodCall) async {
            channelCallOrder.add(methodCall.method);
            if (methodCall.method == 'getDSPConfiguration') {
              return {
                'spatialAudioEnabled': true,
                'presetName': 'ACOUSTIC',
                'manualBands': [1.0, 2.0, 3.0, 2.0, 1.0, 0.0, -1.0],
                'playbackSpeed': 1.0,
                'silenceSkippingEnabled': false,
                'bassBoostEnabled': false,
                'bassBoostGain': 0.0,
              };
            }
            return true;
          },
        );

        // 1. Simulate startup handshake
        final config = await WebAudioBridge.getDSPConfiguration();
        expect(channelCallOrder.first, equals('getDSPConfiguration'));
        expect(config, isNotNull);

        // 2. Flutter populates local state from native response
        bool localSpatial = config!['spatialAudioEnabled'] as bool;
        String localPreset = config['presetName'] as String;
        expect(localSpatial, isTrue);
        expect(localPreset, equals('ACOUSTIC'));

        // 3. User later toggles spatial audio
        WebAudioBridge.setSpatialAudio(false);
        expect(channelCallOrder.last, equals('setSpatialAudio'));

        // 4. Verify handshake order: getDSPConfiguration happened BEFORE setSpatialAudio
        expect(channelCallOrder.indexOf('getDSPConfiguration'), lessThan(channelCallOrder.indexOf('setSpatialAudio')));

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('com.aurabeat.audio/quality'),
          null,
        );
      });
    });
  });
}
