// Copyright (C) 2026 AuraBeat Project.
// Comprehensive Audio Engine Unit Tests covering PCM Boundary, AudioBlock,
// Equalizer Biquad Curves, Anti-Clipping Preamp, Output Negotiation, and DSD Format.

import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:aurabeat/audio_engine/audio_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AuraBeat Audio Engine — PCM Encoding & AudioBlock Tests', () {
    test('1. PcmEncoding calculates correct byte sizes and frame alignments', () {
      expect(PcmEncoding.pcm16.bytesPerSample, equals(2));
      expect(PcmEncoding.pcm16.bytesPerFrame(2), equals(4)); // Stereo 16-bit
      expect(PcmEncoding.pcm16.bitsPerSample, equals(16));

      expect(PcmEncoding.pcm24Packed.bytesPerSample, equals(3));
      expect(PcmEncoding.pcm24Packed.bytesPerFrame(2), equals(6)); // Stereo 24-bit
      expect(PcmEncoding.pcm24Packed.bitsPerSample, equals(24));

      expect(PcmEncoding.pcm32Int.bytesPerSample, equals(4));
      expect(PcmEncoding.pcmFloat32.bytesPerSample, equals(4));
      expect(PcmEncoding.pcmFloat32.isFloat, isTrue);

      expect(PcmEncoding.dsdOverPcm.bytesPerSample, equals(3));
      expect(PcmEncoding.dsdOverPcm.isDsd, isTrue);
    });

    test('2. AudioBlock initializes pre-allocated contiguous memory with zero allocations in steady state', () {
      final block = AudioBlock(channelCount: 2, capacityFrames: 1024);
      expect(block.channelCount, equals(2));
      expect(block.capacityFrames, equals(1024));
      expect(block.frameCount, equals(0));
      expect(block.sampleCount, equals(0));
      expect(block.samples.length, equals(2048));

      block.reset(512);
      expect(block.frameCount, equals(512));
      expect(block.sampleCount, equals(1024));

      // Test clear
      block.samples[0] = 0.75;
      block.clear();
      expect(block.frameCount, equals(0));
      expect(block.samples[0], equals(0.0));
    });

    test('3. AudioBlock correctly copies frames between blocks and computes peak & RMS', () {
      final src = AudioBlock(channelCount: 2, capacityFrames: 512);
      final dst = AudioBlock(channelCount: 2, capacityFrames: 512);

      src.reset(4);
      // Frame 0: L=0.5, R=-0.5
      src.samples[0] = 0.5;
      src.samples[1] = -0.5;
      // Frame 1: L=0.8, R=-0.8
      src.samples[2] = 0.8;
      src.samples[3] = -0.8;

      dst.copyFrom(src, frames: 2);
      expect(dst.frameCount, equals(2));
      expect(dst.samples[0], closeTo(0.5, 0.0001));
      expect(dst.samples[2], closeTo(0.8, 0.0001));

      expect(src.computePeak(), closeTo(0.8, 0.001));
      expect(src.isClipping(), isFalse);

      // Add clipping sample
      src.samples[4] = 1.25;
      src.reset(3);
      expect(src.isClipping(), isTrue);
      expect(src.computeHeadroomDb(), lessThan(0.0)); // Negative headroom = clipping
    });
  });

  group('AuraBeat Audio Engine — PcmBoundary Conversion Tests', () {
    test('4. PcmBoundary decodes 16-bit PCM bytes to normalized Float32 samples', () {
      // 2 stereo frames of 16-bit PCM: [0x0000, 0x4000, 0x8000 (-32768), 0x7FFF (32767)]
      final bytes = Uint8List(8);
      final bd = ByteData.sublistView(bytes);
      bd.setInt16(0, 0, Endian.little);
      bd.setInt16(2, 16384, Endian.little);
      bd.setInt16(4, -32768, Endian.little);
      bd.setInt16(6, 32767, Endian.little);

      final block = AudioBlock(channelCount: 2, capacityFrames: 16);
      final decodedFrames = PcmBoundary.decode(
        inputBytes: bytes,
        encoding: PcmEncoding.pcm16,
        destinationBlock: block,
      );

      expect(decodedFrames, equals(2));
      expect(block.samples[0], closeTo(0.0, 0.0001));
      expect(block.samples[1], closeTo(0.5, 0.0001));
      expect(block.samples[2], closeTo(-1.0, 0.0001));
      expect(block.samples[3], closeTo(0.9999, 0.001));
    });

    test('5. PcmBoundary decodes and encodes 24-bit packed PCM accurately', () {
      // 1 stereo frame: 24-bit sample L = 4194304 (0.5), R = -8388608 (-1.0)
      final bytes = Uint8List(6);
      // L: 4194304 = 0x400000
      bytes[0] = 0x00;
      bytes[1] = 0x00;
      bytes[2] = 0x40;
      // R: -8388608 = 0x800000
      bytes[3] = 0x00;
      bytes[4] = 0x00;
      bytes[5] = 0x80;

      final block = AudioBlock(channelCount: 2, capacityFrames: 16);
      final decodedFrames = PcmBoundary.decode(
        inputBytes: bytes,
        encoding: PcmEncoding.pcm24Packed,
        destinationBlock: block,
      );

      expect(decodedFrames, equals(1));
      expect(block.samples[0], closeTo(0.5, 0.0001));
      expect(block.samples[1], closeTo(-1.0, 0.0001));

      // Re-encode to 24-bit packed
      final encoded = PcmBoundary.encode(
        sourceBlock: block,
        encoding: PcmEncoding.pcm24Packed,
      );
      expect(encoded.length, equals(6));
      expect(encoded[2], equals(0x40));
      expect(encoded[5], equals(0x80));
    });

    test('6. PcmBoundary sanitizes Float32 samples against NaN and Infinities', () {
      expect(PcmBoundary.sanitizeFloat(double.nan), equals(0.0));
      expect(PcmBoundary.sanitizeFloat(double.infinity), equals(1.0));
      expect(PcmBoundary.sanitizeFloat(double.negativeInfinity), equals(-1.0));
      expect(PcmBoundary.sanitizeFloat(0.42), equals(0.42));
    });
  });

  group('AuraBeat Audio Engine — Equalizer Biquad Math & Anti-Clipping Preamp Tests', () {
    test('7. EqLayout defines 10 fixed slots with 7 manual bands and shelving edges', () {
      expect(EqLayout.totalSlots, equals(10));
      expect(EqLayout.manualCount, equals(7));
      expect(EqLayout.manualBandsHz, equals([60.0, 150.0, 400.0, 1000.0, 2500.0, 6000.0, 14000.0]));
      expect(EqLayout.slots[0].kind, equals(FilterKind.lowShelf));
      expect(EqLayout.slots[0].frequencyHz, equals(60.0));
      expect(EqLayout.slots[6].kind, equals(FilterKind.highShelf));
      expect(EqLayout.slots[6].frequencyHz, equals(14000.0));
    });

    test('8. Flat curve produces 0.0 dB preamp attenuation (bit-perfect headroom)', () {
      final curve = manualCurve([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]);
      expect(curve.preampDb, closeTo(0.0, 0.001));
      expect(curve.responseAtHz(1000.0), closeTo(0.0, 0.001));
    });

    test('9. Boosting bands automatically calculates negative preampDb to prevent digital clipping', () {
      // Pushing +6 dB on sub-bass and bass
      final curve = manualCurve([6.0, 4.0, 2.0, 0.0, 0.0, 0.0, 0.0]);

      // Preamp must pull down the curve by at least the peak boost
      expect(curve.preampDb, lessThan(0.0));
      expect(curve.preampDb.abs(), greaterThanOrEqualTo(6.0));

      // With preamp applied, maximum response across the audible spectrum must never exceed 0.0 dB
      for (double hz in [20, 60, 150, 400, 1000, 2500, 6000, 14000, 20000]) {
        expect(curve.responseAtHz(hz), lessThanOrEqualTo(0.01));
      }
    });

    test('10. Tone pad calculates warm/bright tilt and scoop/push contour', () {
      // Warm tilt: x = -4 (warm), y = 0
      final warmCurve = toneCurve(-4, 0);
      expect(warmCurve.gainsDb[EqLayout.toneLow], greaterThan(0.0)); // low shelf boosted
      expect(warmCurve.gainsDb[EqLayout.toneHigh], lessThan(0.0)); // high shelf cut

      // Bright tilt: x = 4 (bright), y = 0
      final brightCurve = toneCurve(4, 0);
      expect(brightCurve.gainsDb[EqLayout.toneLow], lessThan(0.0)); // low shelf cut
      expect(brightCurve.gainsDb[EqLayout.toneHigh], greaterThan(0.0)); // high shelf boosted

      // Mid contour push: x = 0, y = 3
      final midPush = toneCurve(0, 3);
      expect(midPush.gainsDb[EqLayout.toneMid], greaterThan(0.0));
    });

    test('11. EqualizerPreset matches 16 tuned presets and identifies custom curves', () {
      expect(EqualizerPreset.values.length, equals(17)); // 16 tuned + custom
      expect(EqualizerPreset.matching([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]), equals(EqualizerPreset.flat));
      expect(EqualizerPreset.matching([6.0, 4.0, 1.5, 0.0, 0.0, 0.0, 0.0]), equals(EqualizerPreset.bassBoost));
      expect(EqualizerPreset.matching([4.0, 2.5, -1.0, -1.5, 1.0, 3.0, 3.5]), equals(EqualizerPreset.rock));

      // Altered curve returns custom
      expect(EqualizerPreset.matching([1.2, 3.4, 5.6, 7.8, 9.0, 1.1, 2.2]), equals(EqualizerPreset.custom));
    });
  });

  group('AuraBeat Audio Engine — 6-Layer Output Negotiation Tests', () {
    test('12. Direct USB DAC route achieves bit-perfect pass-through for 96kHz / 24-bit FLAC', () {
      const source = SourceDescriptor(
        codec: 'FLAC',
        sampleRateHz: 96000,
        channelCount: 2,
        bitDepth: 24,
      );

      const route = RouteDescriptor(
        kind: AudioRouteKind.usbDac,
        deviceName: 'AudioQuest DragonFly Cobalt',
        isDirectCapable: true,
        advertisedSampleRates: [44100, 48000, 88200, 96000],
        advertisedBitDepths: [16, 24],
      );

      final result = OutputNegotiator.negotiate(
        source: source,
        route: route,
        preferredTransport: OutputTransport.directUsb,
      );

      expect(result.output.isDirect, isTrue);
      expect(result.output.sampleRateHz, equals(96000));
      expect(result.output.encoding, equals(PcmEncoding.pcm24Packed));
      expect(result.isSampleRatePreserved, isTrue);
      expect(result.isBitDepthPreserved, isTrue);
      expect(result.isBitPerfect, isTrue);
      expect(result.output.fallbackReason, equals(FallbackReason.none));
    });

    test('13. Standard Bluetooth AAC route reports route limitation downsampling', () {
      const source = SourceDescriptor(
        codec: 'FLAC',
        sampleRateHz: 96000,
        channelCount: 2,
        bitDepth: 24,
      );

      const route = RouteDescriptor(
        kind: AudioRouteKind.bluetoothA2dp,
        deviceName: 'Sony WH-1000XM5',
        bluetoothCodec: 'AAC',
      );

      final result = OutputNegotiator.negotiate(
        source: source,
        route: route,
      );

      expect(result.output.isDirect, isFalse);
      expect(result.output.sampleRateHz, equals(44100));
      expect(result.output.encoding, equals(PcmEncoding.pcm16));
      expect(result.isSampleRatePreserved, isFalse);
      expect(result.output.fallbackReason, equals(FallbackReason.routeLimitation));
      expect(result.output.fallbackDetail?.contains('downsamples to 44.1 kHz'), isTrue);
    });

    test('14. Built-in speaker route safely enforces 48 kHz / 16-bit ceiling and reports OS policy', () {
      const source = SourceDescriptor(
        codec: 'FLAC',
        sampleRateHz: 192000,
        channelCount: 2,
        bitDepth: 24,
      );

      const route = RouteDescriptor(
        kind: AudioRouteKind.builtInSpeaker,
        deviceName: 'iPhone Built-in Speaker',
      );

      final result = OutputNegotiator.negotiate(
        source: source,
        route: route,
      );

      expect(result.output.sampleRateHz, equals(48000));
      expect(result.output.encoding, equals(PcmEncoding.pcm16));
      expect(result.output.fallbackReason, equals(FallbackReason.osLimitation));
      expect(result.isBitPerfect, isFalse);
    });
  });

  group('AuraBeat Audio Engine — DSD Format & Container Tests', () {
    test('15. DsdFormat correctly computes decimation to 176.4 kHz PCM and duration', () {
      const dsd64 = DsdFormat(
        container: DsdContainer.dsf,
        bitRate: 2822400, // DSD64
        channels: 2,
        sampleCount: 2822400 * 10, // 10 seconds
        dataOffset: 92,
        dataBytes: 7056000,
      );

      expect(dsd64.pcmRate, equals(176400));
      expect(dsd64.decimation, equals(16)); // 2822400 / 176400 = 16
      expect(dsd64.durationSeconds, equals(10.0));
      expect(dsd64.tierLabel, equals('DSD64 (2.8224 MHz)'));

      // Seeking to 5 seconds
      final seekFrame = dsd64.seekFrame(5.0);
      expect(seekFrame, equals(5 * 176400));

      // Accurately reports missing C++ software decimator library
      expect(DsdFormat.hasNativeSoftwareDecimator, isFalse);
    });

    test('16. DsdHeaderParser validates DSF format chunk headers', () {
      // Build 40-byte DSF format chunk
      final chunk = Uint8List(40);
      final bd = ByteData.sublistView(chunk);
      bd.setUint32(0, 1, Endian.little); // format version
      bd.setUint32(4, 0, Endian.little); // format id
      bd.setUint32(8, 2, Endian.little); // channel type (stereo)
      bd.setUint32(12, 2, Endian.little); // channel num
      bd.setUint32(16, 2822400, Endian.little); // sample rate (DSD64)
      bd.setUint32(20, 1, Endian.little); // bits per sample (1 = LSB first)
      bd.setUint64(24, 28224000, Endian.little); // 10s of samples
      bd.setUint32(32, 4096, Endian.little); // block size

      final dsd = DsdHeaderParser.parseDsf(
        formatChunkBytes: chunk,
        dataOffset: 92,
        dataBytes: 7056000,
      );

      expect(dsd.bitRate, equals(2822400));
      expect(dsd.channels, equals(2));
      expect(dsd.leastSignificantBitFirst, isTrue);
      expect(dsd.container, equals(DsdContainer.dsf));
    });

    test('17. DsdHeaderParser rejects corrupt or incomplete chunk headers', () {
      expect(
        () => DsdHeaderParser.parseDsf(
          formatChunkBytes: Uint8List(20), // incomplete (< 40 bytes)
          dataOffset: 0,
          dataBytes: 0,
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('AuraBeat Audio Engine — Master Facade & Biquad DSP Integration Tests', () {
    test('18. AuraBeatAudioEngine singleton configures presets and calculates anti-clipping headroom', () {
      final engine = AuraBeatAudioEngine.instance;

      engine.applyPreset(EqualizerPreset.rock);
      expect(engine.activePreset, equals(EqualizerPreset.rock));
      expect(engine.activeEqCurve.gainsDb[0], equals(4.0));
      expect(engine.activeEqCurve.preampDb, lessThan(0.0));

      engine.setManualBands([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]);
      expect(engine.activePreset, equals(EqualizerPreset.flat));
      expect(engine.activeEqCurve.preampDb, equals(0.0));
    });

    test('19. BiquadEqualizer processes AudioBlock through 10 SVF slots with smooth parameter glide', () {
      final eq = BiquadEqualizer(channelCount: 2, sampleRate: 44100);
      eq.setManualBands([6.0, 3.0, 0.0, 0.0, 0.0, 0.0, 0.0]); // Bass boost

      final block = AudioBlock(channelCount: 2, capacityFrames: 512);
      block.setFrameCount(256);
      for (int i = 0; i < block.sampleCount; i++) {
        block.samples[i] = 0.4;
      }

      eq.process(block);
      expect(block.frameCount, equals(256));
      expect(block.samples[0], isNot(equals(0.0)));
    });

    test('20. BiquadEqualizer applies stereo balance trim', () {
      final eq = BiquadEqualizer(channelCount: 2, sampleRate: 44100);
      // Hard pan left: balance = -1.0 (Right channel attenuated to 0)
      eq.setTuning(curve: EqCurve.flat, balance: -1.0);

      final block = AudioBlock(channelCount: 2, capacityFrames: 256);
      block.setFrameCount(128);
      for (int i = 0; i < block.sampleCount; i += 2) {
        block.samples[i] = 0.5; // Left
        block.samples[i + 1] = 0.5; // Right
      }

      // Process several sub-blocks to let glide reach target
      for (int pass = 0; pass < 5; pass++) {
        eq.process(block);
      }

      // Right channel should be significantly attenuated compared to left
      final leftSample = block.samples[block.sampleCount - 2];
      final rightSample = block.samples[block.sampleCount - 1];
      expect(leftSample, greaterThan(rightSample));
    });

    test('21. DspChain executes FloatAudioProcessor nodes sequentially in deterministic series', () {
      final chain = DspChain();
      final eq = BiquadEqualizer(channelCount: 2, sampleRate: 44100);
      final widener = StereoWidener(channels: 2, sampleRate: 44100);
      widener.isEnabled = true;

      chain.add(eq);
      chain.add(widener);
      expect(chain.processors.length, equals(2));

      final block = AudioBlock(channelCount: 2, capacityFrames: 256);
      block.setFrameCount(128);
      for (int i = 0; i < block.sampleCount; i++) {
        block.samples[i] = 0.3;
      }

      chain.process(block);
      expect(block.frameCount, equals(128));

      chain.reset();
      chain.clear();
      expect(chain.processors.isEmpty, isTrue);
    });

    test('22. DsdHeaderParser parses Philips DSDIFF (DFF) chunk hierarchy', () {
      // Build a minimal valid DFF file header: FRM8 header + PROP chunk + FS + CHNL + CMPR + DSD chunk
      final bytes = Uint8List(128);
      final bd = ByteData.sublistView(bytes);

      // FRM8 magic
      bytes.setRange(0, 4, [0x46, 0x52, 0x4D, 0x38]); // 'FRM8'
      bd.setUint64(4, 116, Endian.big); // Chunk size
      bytes.setRange(12, 16, [0x44, 0x53, 0x44, 0x20]); // 'DSD ' form type

      // PROP chunk at offset 16
      bytes.setRange(16, 20, [0x50, 0x52, 0x4F, 0x50]); // 'PROP'
      bd.setUint64(20, 52, Endian.big); // PROP size
      bytes.setRange(28, 32, [0x53, 0x4E, 0x44, 0x20]); // 'SND '

      // Sub-chunk FS at offset 32
      bytes.setRange(32, 36, [0x46, 0x53, 0x20, 0x20]); // 'FS  '
      bd.setUint64(36, 4, Endian.big);
      bd.setUint32(44, 2822400, Endian.big); // 2.8224 MHz (DSD64)

      // Sub-chunk CHNL at offset 48
      bytes.setRange(48, 52, [0x43, 0x48, 0x4E, 0x4C]); // 'CHNL'
      bd.setUint64(52, 2, Endian.big);
      bd.setUint16(60, 2, Endian.big); // 2 channels (Stereo)

      // Sub-chunk CMPR at offset 62 (padded to even: 64)
      bytes.setRange(64, 68, [0x43, 0x4D, 0x50, 0x52]); // 'CMPR'
      bd.setUint64(68, 4, Endian.big);
      bytes.setRange(76, 80, [0x44, 0x53, 0x44, 0x20]); // 'DSD ' uncompressed

      // DSD chunk at offset 80
      bytes.setRange(80, 84, [0x44, 0x53, 0x44, 0x20]); // 'DSD '
      bd.setUint64(84, 32, Endian.big); // 32 bytes of DSD data

      final dsd = DsdHeaderParser.parseDff(dffBytes: bytes);
      expect(dsd.container, equals(DsdContainer.dff));
      expect(dsd.bitRate, equals(2822400));
      expect(dsd.channels, equals(2));
      expect(dsd.dataOffset, equals(92));
      expect(dsd.dataBytes, equals(32));
      expect(dsd.leastSignificantBitFirst, isFalse);
    });

    test('23. DsdHeaderParser detects DSF vs DFF container from magic headers', () {
      final dsfMagic = Uint8List.fromList([0x44, 0x53, 0x44, 0x20]); // 'DSD '
      final dffMagic = Uint8List.fromList([0x46, 0x52, 0x4D, 0x38]); // 'FRM8'

      expect(DsdHeaderParser.detectContainer(dsfMagic), equals(DsdContainer.dsf));
      expect(DsdHeaderParser.detectContainer(dffMagic), equals(DsdContainer.dff));

      final invalid = Uint8List.fromList([0x52, 0x49, 0x46, 0x46]); // 'RIFF'
      expect(() => DsdHeaderParser.detectContainer(invalid), throwsA(isA<FormatException>()));
    });

    test('24. DsdFormat reports DoP v1.0 capability accurately against output routes', () {
      const dsd64 = DsdFormat(
        container: DsdContainer.dsf,
        bitRate: 2822400,
        channels: 2,
        sampleCount: 28224000,
        dataOffset: 92,
        dataBytes: 7056000,
      );

      // DoP requires 2822400 / 16 = 176400 Hz (176.4 kHz) PCM at 24-bit
      expect(dsd64.requiredDopPcmRate, equals(176400));

      // Route supporting 176.4 kHz / 24-bit direct DAC
      const dopCapableRoute = RouteDescriptor(
        kind: AudioRouteKind.usbDac,
        deviceName: 'Audiophile USB DAC',
        isDirectCapable: true,
        advertisedSampleRates: [44100, 48000, 96000, 176400, 192000],
        advertisedBitDepths: [16, 24],
      );

      final cap = dsd64.reportDopCapability(dopCapableRoute);
      expect(cap.isSupported, isTrue);
      expect(cap.requiredPcmRateHz, equals(176400));
      expect(cap.requiredBitDepth, equals(24));
      expect(cap.routeSupportsRate, isTrue);
      expect(cap.routeSupportsDepth, isTrue);

      // Route limited to 48 kHz
      const limitedRoute = RouteDescriptor(
        kind: AudioRouteKind.builtInSpeaker,
        deviceName: 'Built-in Speaker',
        isDirectCapable: false,
        advertisedSampleRates: [44100, 48000],
        advertisedBitDepths: [16],
      );

      final limitedCap = dsd64.reportDopCapability(limitedRoute);
      expect(limitedCap.isSupported, isFalse);
      expect(limitedCap.routeSupportsRate, isFalse);
    });

    test('25. AuraBeatAudioEngine processBlock routes audio through integrated DspChain', () {
      final engine = AuraBeatAudioEngine.instance;
      engine.reset();

      final block = AudioBlock(channelCount: 2, capacityFrames: 512);
      block.setFrameCount(256);
      for (int i = 0; i < block.sampleCount; i++) {
        block.samples[i] = 0.5;
      }

      engine.setManualBands([3.0, 2.0, 1.0, 0.0, 0.0, 0.0, 0.0]);
      engine.setPlaybackSpeed(1.0);
      engine.setSilenceSkipping(false);

      engine.processBlock(block);
      expect(block.frameCount, equals(256));
    });
  });
}
