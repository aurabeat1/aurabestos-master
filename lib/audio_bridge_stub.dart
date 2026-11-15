class WebAudioBridge {
  static void init() {}
  static void play(String title, [String? url]) {}
  static void pause() {}
  static void setSpatial(bool enabled, double width, double depth, double intensity) {}
  static void setVolume(double volume) {}
  static void setBassBoost(bool enabled, [double gainDb = 9.0]) {}
  static void setEqBand(int index, double gainDb) {}
  static void setEqualizer(List<double> bands) {}
}
