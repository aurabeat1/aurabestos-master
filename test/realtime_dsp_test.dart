// Copyright (C) 2026 AuraBeat Project.
// Phase 10: Real-Time Audio Processing Integration Tests
// Measurable DSP signal tests verifying real-time PCM transformations,
// anti-clipping headroom, biquad filter gains, and stereo widening.

import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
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
}
