import 'dart:js_interop';

@JS('AuraBeatAudio')
external _AuraBeatAudioJs? get _auraBeatAudio;

@JS()
@staticInterop
class _AuraBeatAudioJs {}

extension _AuraBeatAudioJsExtension on _AuraBeatAudioJs {
  external void init();
  external void play(String title, [String? url]);
  external void pause();
  external void setSpatial(bool enabled, double width, double depth, double intensity);
  external void setVolume(double volume);
  external void setBassBoost(bool enabled, double gainDb);
  external void setSubBass(bool enabled, double gainDb);
  external void setEqBand(int index, double gainDb);
}

class WebAudioBridge {
  static void init() {
    try {
      _auraBeatAudio?.init();
    } catch (_) {}
  }

  static void play(String title, [String? url, double sampleRate = 192000.0]) {
    try {
      if (url != null) {
        _auraBeatAudio?.play(title, url);
      } else {
        _auraBeatAudio?.play(title);
      }
    } catch (_) {}
  }

  static void pause() {
    try {
      _auraBeatAudio?.pause();
    } catch (_) {}
  }

  static void setSpatialAudio(bool enabled) {
    try {
      _auraBeatAudio?.setSpatial(enabled, 2.5, 0.0, 0.0);
    } catch (_) {}
  }

  static void setSpatial(bool enabled, [double width = 2.5, double depth = 0.0, double intensity = 0.0]) {
    setSpatialAudio(enabled);
  }

  static void setVolume(double volume) {
    try {
      _auraBeatAudio?.setVolume(volume);
    } catch (_) {}
  }

  static void setBassBoost(bool enabled, [double gainDb = 14.0]) {
    try {
      _auraBeatAudio?.setBassBoost(enabled, gainDb);
    } catch (_) {}
  }

  static void setSubBass(bool enabled, [double gainDb = 14.0]) {
    try {
      _auraBeatAudio?.setSubBass(enabled, gainDb);
    } catch (_) {}
  }

  static void setEqBand(int index, double gainDb) {
    try {
      _auraBeatAudio?.setEqBand(index, gainDb);
    } catch (_) {}
  }

  static void setEqualizer(List<double> bands) {
    try {
      for (int i = 0; i < bands.length; i++) {
        _auraBeatAudio?.setEqBand(i, bands[i]);
      }
    } catch (_) {}
  }

  static void setEqualizerMode(String mode) {}

  static void setTonePad(int x, int y, {bool focused = false}) {}

  static void setBalance(double balance) {}

  static void setPreset(String preset) {}

  static Future<Map<String, dynamic>?> getDSPConfiguration() async => null;

  static Future<Map<String, dynamic>?> getDSPDiagnostics() async => null;

  static void setPlaybackSpeed(double speed) {}

  static void setSilenceSkipping(bool enabled) {}

  static Future<void> setModernHlsTapEnabled(bool enabled) async {}

  static Future<bool> isModernHlsTapEnabled() async => false;

  static Future<Map<String, dynamic>?> getPipelineTelemetry() async => null;
}
