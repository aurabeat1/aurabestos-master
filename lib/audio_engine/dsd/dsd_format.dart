// Copyright (C) 2026 AuraBeat Project.
// Adapted from BitChord audio engine (Apache License 2.0).

import 'dart:typed_data';

/// DSD file container format.
enum DsdContainer {
  dsf,
  dff,
}

/// DSD stream descriptor modeling bit rate, channels, decimation, and container framing.
class DsdFormat {
  final DsdContainer container;
  final int bitRate;
  final int channels;
  final int sampleCount;
  final int dataOffset;
  final int dataBytes;
  final bool leastSignificantBitFirst;
  final int blockBytes;

  const DsdFormat({
    required this.container,
    required this.bitRate,
    required this.channels,
    required this.sampleCount,
    required this.dataOffset,
    required this.dataBytes,
    this.leastSignificantBitFirst = false,
    this.blockBytes = 4096,
  });

  /// Canonical target decimation PCM sample rate: 176.4 kHz.
  static const int pcmDecimationRate = 176400;

  /// Instance getter for decimation PCM sample rate.
  int get pcmRate => pcmDecimationRate;

  /// Decimation factor from 1-bit DSD to 176.4 kHz PCM.
  int get decimation => bitRate ~/ pcmRate;

  /// Number of equivalent 176.4 kHz PCM frames.
  int get pcmFrames => (sampleCount + decimation - 1) ~/ decimation;

  /// Duration in microseconds.
  int get durationUs => (sampleCount * 1000000) ~/ bitRate;

  /// Duration in seconds.
  double get durationSeconds => sampleCount / bitRate;

  /// Bytes per channel in 1-bit representation.
  int get bytesPerChannel => (sampleCount + 7) ~/ 8;

  /// Supported DSD rates (DSD64 to DSD1024).
  static const List<int> supportedBitRates = [
    2822400,  // DSD64  (64 * 44.1 kHz)
    5644800,  // DSD128 (128 * 44.1 kHz)
    11289600, // DSD256 (256 * 44.1 kHz)
    22579200, // DSD512 (512 * 44.1 kHz)
    45158400, // DSD1024
  ];

  static bool supportsBitRate(int rate) => supportedBitRates.contains(rate);

  /// Computes target PCM frame for seeking.
  int seekFrame(double timeSeconds) {
    if (timeSeconds <= 0.0) return 0;
    if (timeSeconds >= durationSeconds) return pcmFrames;
    return (timeSeconds * pcmRate).toInt().clamp(0, pcmFrames);
  }

  /// Evaluates whether native raw software decimation is available on the current runtime.
  ///
  /// Strictly reports false on standard Flutter/Dart environments because the proprietary
  /// C++ JNI library (bitchord_dsd) is not compiled or bundled.
  static bool get hasNativeSoftwareDecimator => false;

  /// Human-readable tier label (e.g. "DSD64 (2.8224 MHz)").
  String get tierLabel {
    switch (bitRate) {
      case 2822400: return 'DSD64 (2.8224 MHz)';
      case 5644800: return 'DSD128 (5.6448 MHz)';
      case 11289600: return 'DSD256 (11.2896 MHz)';
      case 22579200: return 'DSD512 (22.5792 MHz)';
      default: return 'DSD (${(bitRate / 1000000.0).toStringAsFixed(2)} MHz)';
    }
  }
}

/// Parses DSF and DFF chunk headers and validates container metadata.
class DsdHeaderParser {
  /// Parses DSF 'fmt ' chunk bytes (at least 40 bytes) and creates a validated [DsdFormat].
  static DsdFormat parseDsf({
    required Uint8List formatChunkBytes,
    required int dataOffset,
    required int dataBytes,
  }) {
    if (formatChunkBytes.length < 40) {
      throw FormatException('Incomplete DSF format chunk: ${formatChunkBytes.length} bytes');
    }

    final bd = ByteData.sublistView(formatChunkBytes);
    final formatVersion = bd.getUint32(0, Endian.little);
    final formatId = bd.getUint32(4, Endian.little);

    if (formatVersion != 1 || formatId != 0) {
      throw FormatException('Unsupported DSF format: version=$formatVersion, id=$formatId');
    }

    // channelType is at offset 8 (1 = mono, 2 = stereo)
    final channelNum = bd.getUint32(12, Endian.little);

    if (channelNum < 1 || channelNum > 2) {
      throw FormatException('AuraBeat supports mono or stereo DSD; found $channelNum channels');
    }

    final sampleRate = bd.getUint32(16, Endian.little);
    final bitsPerSample = bd.getUint32(20, Endian.little);
    final sampleCount = bd.getUint64(24, Endian.little);
    final blockSize = bd.getUint32(32, Endian.little);

    if (!DsdFormat.supportsBitRate(sampleRate)) {
      throw FormatException('Unsupported DSD sample rate: $sampleRate Hz');
    }

    if (blockSize != 4096) {
      throw FormatException('Unsupported DSF block size: $blockSize (expected 4096)');
    }

    return DsdFormat(
      container: DsdContainer.dsf,
      bitRate: sampleRate,
      channels: channelNum,
      sampleCount: sampleCount,
      dataOffset: dataOffset,
      dataBytes: dataBytes,
      leastSignificantBitFirst: bitsPerSample == 1,
      blockBytes: blockSize,
    );
  }
}
