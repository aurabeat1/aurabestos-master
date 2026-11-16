// Copyright (C) 2026 AuraBeat Project.
// Adapted from BitChord Desktop audio engine (Audio Pipeline Telemetry Snapshot).

/// Immutable snapshot of the playback signal chain across decoding, DSP, and hardware sink stages.
class AudioPipelineTelemetry {
  final String? sourceFormat;
  final String? decoderName;
  final int? decodedSampleRateHz;
  final int? decodedChannels;
  final int? outputSampleRateHz;
  final int? outputChannels;
  final bool? outputIsFloat;
  final int? outputBytesPerSample;
  final String? deviceName;
  final int bufferBytes;
  final bool equalizerEnabled;
  final bool skipSilence;
  final double playbackSpeed;
  final bool spatialEnabled;
  final bool realtimeTapActive;
  final double preampAttenuationDb;
  final int tapCallbackCount;
  final int processedFrames;
  final bool isHlsStream;
  final bool isFairPlayStream;
  final bool modernHlsTapEnabled;

  const AudioPipelineTelemetry({
    this.sourceFormat,
    this.decoderName,
    this.decodedSampleRateHz,
    this.decodedChannels,
    this.outputSampleRateHz,
    this.outputChannels,
    this.outputIsFloat,
    this.outputBytesPerSample,
    this.deviceName,
    this.bufferBytes = 0,
    this.equalizerEnabled = false,
    this.skipSilence = false,
    this.playbackSpeed = 1.0,
    this.spatialEnabled = false,
    this.realtimeTapActive = false,
    this.preampAttenuationDb = 0.0,
    this.tapCallbackCount = 0,
    this.processedFrames = 0,
    this.isHlsStream = false,
    this.isFairPlayStream = false,
    this.modernHlsTapEnabled = false,
  });

  /// Whether the decoded stream must be resampled to match output device capabilities.
  bool get resampling =>
      decodedSampleRateHz != null &&
      outputSampleRateHz != null &&
      decodedSampleRateHz != outputSampleRateHz;

  /// Human-friendly display label for the active decoder.
  String get decoderLabel {
    if (decoderName == null) return 'Unknown';
    switch (decoderName!.toLowerCase()) {
      case 'flac':
        return 'FLAC Lossless';
      case 'alac':
        return 'Apple Lossless (ALAC)';
      case 'pcm':
      case 'wav':
        return 'Linear PCM';
      case 'aac':
        return 'AAC-LC';
      case 'mp3':
        return 'MPEG Layer 3 (MP3)';
      case 'opus':
        return 'Opus Interactive';
      case 'eac3':
      case 'eac3-joc':
        return 'Dolby Atmos (E-AC-3 JOC)';
      default:
        return decoderName!.toUpperCase();
    }
  }

  Map<String, dynamic> toMap() {
    return {
      'sourceFormat': sourceFormat,
      'decoderName': decoderName,
      'decoderLabel': decoderLabel,
      'decodedSampleRateHz': decodedSampleRateHz,
      'decodedChannels': decodedChannels,
      'outputSampleRateHz': outputSampleRateHz,
      'outputChannels': outputChannels,
      'outputIsFloat': outputIsFloat,
      'outputBytesPerSample': outputBytesPerSample,
      'deviceName': deviceName,
      'bufferBytes': bufferBytes,
      'resampling': resampling,
      'equalizerEnabled': equalizerEnabled,
      'skipSilence': skipSilence,
      'playbackSpeed': playbackSpeed,
      'spatialEnabled': spatialEnabled,
      'realtimeTapActive': realtimeTapActive,
      'preampAttenuationDb': preampAttenuationDb,
      'tapCallbackCount': tapCallbackCount,
      'processedFrames': processedFrames,
      'isHlsStream': isHlsStream,
      'isFairPlayStream': isFairPlayStream,
      'modernHlsTapEnabled': modernHlsTapEnabled,
    };
  }

  factory AudioPipelineTelemetry.fromMap(Map<String, dynamic> map) {
    return AudioPipelineTelemetry(
      sourceFormat: map['sourceFormat'] as String?,
      decoderName: map['decoderName'] as String?,
      decodedSampleRateHz: map['decodedSampleRateHz'] as int?,
      decodedChannels: map['decodedChannels'] as int?,
      outputSampleRateHz: map['outputSampleRateHz'] as int?,
      outputChannels: map['outputChannels'] as int?,
      outputIsFloat: map['outputIsFloat'] as bool?,
      outputBytesPerSample: map['outputBytesPerSample'] as int?,
      deviceName: map['deviceName'] as String?,
      bufferBytes: (map['bufferBytes'] as num?)?.toInt() ?? 0,
      equalizerEnabled: map['equalizerEnabled'] as bool? ?? false,
      skipSilence: map['skipSilence'] as bool? ?? false,
      playbackSpeed: (map['playbackSpeed'] as num?)?.toDouble() ?? 1.0,
      spatialEnabled: map['spatialEnabled'] as bool? ?? false,
      realtimeTapActive: map['realtimeTapActive'] as bool? ?? false,
      preampAttenuationDb: (map['preampAttenuationDb'] as num?)?.toDouble() ?? 0.0,
      tapCallbackCount: (map['tapCallbackCount'] as num?)?.toInt() ?? 0,
      processedFrames: (map['processedFrames'] as num?)?.toInt() ?? 0,
      isHlsStream: map['isHlsStream'] as bool? ?? false,
      isFairPlayStream: map['isFairPlayStream'] as bool? ?? false,
      modernHlsTapEnabled: map['modernHlsTapEnabled'] as bool? ?? false,
    );
  }
}
