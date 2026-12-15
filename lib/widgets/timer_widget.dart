import 'package:material_ui/material_ui.dart';

class TimerWidget extends StatefulWidget {
  final int initialSeconds;

  const TimerWidget({super.key, this.initialSeconds = 60});

  @override
  State<TimerWidget> createState() => _TimerWidgetState();
}

class _TimerWidgetState extends State<TimerWidget> {
  late int _remainingSeconds;

  @override
  void initState() {
    super.initState();
    _remainingSeconds = widget.initialSeconds;
  }

  @override
  Widget build(BuildContext context) {
    return Text('$_remainingSeconds');
  }
}
