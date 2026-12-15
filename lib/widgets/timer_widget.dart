import 'package:flutter/material.dart';
import 'package:bonobos_gym/services/alarm_sound_player.dart';

class TimerWidget extends StatefulWidget {
  final int initialSeconds;

  const TimerWidget({super.key, this.initialSeconds = 60});

  @override
  State<TimerWidget> createState() => _TimerWidgetState();
}

class _TimerWidgetState extends State<TimerWidget> {
  late int _remainingSeconds;
  bool _alarmPlayed = false;
  final AlarmSoundPlayer _alarmPlayer = AlarmSoundPlayer();

  @override
  void initState() {
    super.initState();
    _remainingSeconds = widget.initialSeconds;
  }

  void _onTick() {
    if (_remainingSeconds > 0) {
      setState(() {
        _remainingSeconds--;
      });

      if (_remainingSeconds == 0 && !_alarmPlayed) {
        _alarmPlayed = true;
        _alarmPlayer.playAlarm(assetPath: 'sounds/gorila.mp3');
      }
    }
  }

  // Llama a esto cuando reinicies el cronómetro
  void _resetTimer({int? seconds}) {
    setState(() {
      _remainingSeconds = seconds ?? widget.initialSeconds;
      _alarmPlayed = false;
    });
    _alarmPlayer.stop();
  }

  @override
  void dispose() {
    _alarmPlayer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text('$_remainingSeconds');
  }
}
