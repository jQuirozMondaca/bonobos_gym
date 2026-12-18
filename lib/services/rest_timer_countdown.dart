class RestTimerCountdown {
  static int secondsRemaining(DateTime deadline, DateTime now) {
    final milliseconds = deadline.difference(now).inMilliseconds;
    if (milliseconds <= 0) return 0;
    return (milliseconds + 999) ~/ 1000;
  }
}
