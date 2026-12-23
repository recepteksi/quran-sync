import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:quran_sync/src/quran_player.dart';

/// For apps without a timer of their own: keeps [player]'s position moving while
/// [child] is on screen, with one one-shot timer re-armed after every tick.
class QuranTicker extends StatefulWidget {
  /// Ticks [player] while it is in the tree; shows [child].
  const QuranTicker({super.key, required this.player, required this.child});

  /// The player to tick.
  final QuranPlayer player;

  /// What is shown.
  final Widget child;

  @override
  State<QuranTicker> createState() => _QuranTickerState();
}

class _QuranTickerState extends State<QuranTicker> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _tick();
  }

  void _tick() {
    _timer?.cancel();
    final wait = widget.player.tick() ?? const Duration(milliseconds: 500);
    _timer = Timer(wait, _tick);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
