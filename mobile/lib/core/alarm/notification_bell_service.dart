import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Short in-app bell used when a new notification arrives.
class NotificationBellService {
  NotificationBellService._();

  static final NotificationBellService instance = NotificationBellService._();

  final AudioPlayer _player = AudioPlayer();
  bool _unlocked = false;

  Future<void> unlock() async {
    if (_unlocked) return;
    try {
      await _player.setVolume(0);
      await _player.play(AssetSource('sounds/order_bell.wav'));
      await _player.stop();
      await _player.setVolume(1);
      _unlocked = true;
    } catch (error) {
      debugPrint('Notification bell unlock skipped: $error');
    }
  }

  Future<void> ring({bool urgent = false}) async {
    try {
      await _player.stop();
      await _player.setVolume(1);
      await _player.setReleaseMode(
        urgent ? ReleaseMode.loop : ReleaseMode.release,
      );
      await _player.play(AssetSource('sounds/order_bell.wav'));
      _unlocked = true;
    } catch (error) {
      debugPrint('Notification bell playback skipped: $error');
    }
  }

  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
  }
}

List<T> newlyArrivedItems<T>({
  required Iterable<T> previous,
  required Iterable<T> next,
  required String Function(T item) idOf,
  required bool Function(T item) isUnread,
}) {
  final known = {for (final item in previous) idOf(item)};
  return [
    for (final item in next)
      if (isUnread(item) && !known.contains(idOf(item))) item,
  ];
}
