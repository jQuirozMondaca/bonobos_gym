import 'package:audioplayers/audioplayers.dart';

class AlarmSoundPlayer {
  final AudioPlayer _player = AudioPlayer();

  Future<void> playAlarm({String assetPath = 'sounds/alarm.mp3'}) async {
    // Detiene si ya estaba sonando para reiniciar limpio
    await _player.stop();
    await _player.play(AssetSource(assetPath));
  }

  Future<void> stop() async {
    await _player.stop();
  }

  Future<void> dispose() async {
    await _player.dispose();
  }
}
