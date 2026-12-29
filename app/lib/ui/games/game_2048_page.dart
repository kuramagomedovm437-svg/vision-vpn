import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../theme/app_theme.dart';
import '../widgets/common.dart';

/// 2048 with swipe, arrow keys and one-step undo.
class Game2048Page extends StatefulWidget {
  const Game2048Page({super.key});

  @override
  State<Game2048Page> createState() => _Game2048PageState();
}

class _Game2048PageState extends State<Game2048Page> {
  static const _bestKey = 'game.2048.best';
  static const _size = 4;

  final _focus = FocusNode();
  final _random = Random();
  var _grid = List.generate(_size, (_) => List.filled(_size, 0));
  var _score = 0;
  var _best = 0;
  var _over = false;
  var _won = false;
  var _canUndo = false;
  List<List<int>>? _prevGrid;
  var _prevScore = 0;
  Offset? _dragFrom;

  @override
  void initState() {
    super.initState();
    _loadBest();
    _newGame();
  }

  Future<void> _loadBest() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _best = prefs.getInt(_bestKey) ?? 0);
  }

  void _newGame() {
    setState(() {
      _grid = List.generate(_size, (_) => List.filled(_size, 0));
      _score = 0;
      _over = false;
      _won = false;
      _canUndo = false;
      _prevGrid = null;
      _spawn();
      _spawn();
    });
  }

  void _spawn() {
    final free = <Point<int>>[];
    for (var y = 0; y < _size; y++) {
      for (var x = 0; x < _size; x++) {
        if (_grid[y][x] == 0) free.add(Point(x, y));
      }
    }
    if (free.isEmpty) return;
    final p = free[_random.nextInt(free.length)];
    _grid[p.y][p.x] = _random.nextDouble() < 0.9 ? 2 : 4;
  }

  bool _hasMoves() {
    for (var y = 0; y < _size; y++) {
      for (var x = 0; x < _size; x++) {
        final v = _grid[y][x];
        if (v == 0) return true;
        if (x + 1 < _size && _grid[y][x + 1] == v) return true;
        if (y + 1 < _size && _grid[y + 1][x] == v) return true;
      }
    }
    return false;
  }

  void _move(int dx, int dy) {
    if (_over) return;
    final before = _grid.map((r) => List<int>.from(r)).toList();
    final beforeScore = _score;
    var gained = 0;
    var changed = false;

    for (var line = 0; line < _size; line++) {
      final coords = <Point<int>>[];
      for (var i = 0; i < _size; i++) {
        if (dx != 0) {
          final x = dx > 0 ? _size - 1 - i : i;
          coords.add(Point(x, line));
        } else {
          final y = dy > 0 ? _size - 1 - i : i;
          coords.add(Point(line, y));
        }
      }
      final values = [for (final p in coords) _grid[p.y][p.x]];
      final merged = <int>[];
      for (var i = 0; i < values.length; i++) {
        if (values[i] == 0) continue;
        if (i + 1 < values.length && values[i] == values[i + 1]) {
          final v = values[i] * 2;
          merged.add(v);
          gained += v;
          if (v >= 2048) _won = true;
          i++;
        } else {
          merged.add(values[i]);
        }
      }
      while (merged.length < _size) {
        merged.add(0);
      }
      for (var i = 0; i < _size; i++) {
        final p = coords[i];
        if (_grid[p.y][p.x] != merged[i]) changed = true;
        _grid[p.y][p.x] = merged[i];
      }
    }

    if (!changed) return;

    setState(() {
      _prevGrid = before;
      _prevScore = beforeScore;
      _canUndo = true;
      _score += gained;
      if (_score > _best) {
        _best = _score;
        SharedPreferences.getInstance().then((p) => p.setInt(_bestKey, _best));
      }
      _spawn();
      if (!_hasMoves()) _over = true;
    });
  }

  void _undo() {
    final prev = _prevGrid;
    if (prev == null) return;
    setState(() {
      _grid = prev.map((r) => List<int>.from(r)).toList();
      _score = _prevScore;
      _over = false;
      _canUndo = false;
      _prevGrid = null;
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.keyA) {
      _move(-1, 0);
    } else if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.keyD) {
      _move(1, 0);
    } else if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.keyW) {
      _move(0, -1);
    } else if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.keyS) {
      _move(0, 1);
    } else if (key == LogicalKeyboardKey.keyZ) {
      _undo();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _dragStart(DragStartDetails details) {
    _dragFrom = details.localPosition;
  }

  void _dragUpdate(DragUpdateDetails details) {
    final from = _dragFrom;
    if (from == null) return;
    final delta = details.localPosition - from;
    if (delta.distance < 26) return;
    if (delta.dx.abs() > delta.dy.abs()) {
      _move(delta.dx > 0 ? 1 : -1, 0);
    } else {
      _move(0, delta.dy > 0 ? 1 : -1);
    }
    _dragFrom = null;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);

    return PageBody(
      back: true,
      title: '2048',
      subtitle: 'Свайп, стрелки или WASD',
      bottomPadding: 28,
      maxWidth: 560,
      scroll: false,
      trailing: IconButton(
        onPressed: _newGame,
        tooltip: 'Новая игра',
        icon: const Icon(Icons.refresh_rounded),
      ),
      children: [
        Row(
          children: [
            Pill(
                label: 'Счёт: $_score', active: true, icon: Icons.star_rounded),
            const SizedBox(width: 8),
            Pill(label: 'Рекорд: $_best', icon: Icons.emoji_events_rounded),
            const Spacer(),
            IconButton(
              onPressed: _canUndo ? _undo : null,
              tooltip: 'Отменить ход',
              icon: const Icon(Icons.undo_rounded, size: 18),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: _dragStart,
            onPanUpdate: _dragUpdate,
            onPanCancel: () => _dragFrom = null,
            onTap: _focus.requestFocus,
            child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: colors.border),
                ),
                child: Stack(
                  children: [
                    Column(
                      children: [
                        for (var y = 0; y < _size; y++)
                          Expanded(
                            child: Row(
                              children: [
                                for (var x = 0; x < _size; x++)
                                  Expanded(
                                    child: _Tile(
                                      value: _grid[y][x],
                                      colors: colors,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    if (_over || _won)
                      Positioned.fill(
                        child: ColoredBox(
                          color: colors.background.withValues(alpha: 0.74),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _over
                                      ? Icons.sentiment_dissatisfied_rounded
                                      : Icons.emoji_events_rounded,
                                  size: 36,
                                  color: colors.accent,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  _over ? 'Ходов нет' : '2048 собрано!',
                                  style: TextStyle(
                                    color: colors.text,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Счёт $_score · рекорд $_best',
                                  style: TextStyle(
                                    color: colors.muted,
                                    fontSize: 11,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_won && !_over) ...[
                                      FilledButton(
                                        onPressed: () =>
                                            setState(() => _won = false),
                                        child: const Text('Продолжить'),
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                    OutlinedButton.icon(
                                      onPressed: _newGame,
                                      icon: const Icon(
                                        Icons.refresh_rounded,
                                        size: 17,
                                      ),
                                      label: const Text('Заново'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _canUndo ? _undo : null,
                icon: const Icon(Icons.undo_rounded, size: 17),
                label: const Text('Отменить'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: _newGame,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Новая игра'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 14, color: colors.muted),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Соединяйте одинаковые плитки. Рекорд сохраняется.',
                style: TextStyle(color: colors.muted, fontSize: 10.5),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.value, required this.colors});

  final int value;
  final VisionColors colors;

  @override
  Widget build(BuildContext context) {
    if (value == 0) {
      return Container(
        margin: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: colors.surfaceAlt.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(10),
        ),
      );
    }

    final level = (log(value) / ln2).round().clamp(1, 12);
    final solid = value >= 1024;
    final background = solid
        ? colors.accent
        : colors.accent
            .withValues(alpha: (0.08 + level * 0.055).clamp(0.1, 0.55));
    final foreground = solid
        ? colors.onAccent
        : Color.lerp(colors.text, colors.accent, level * 0.04)!;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      margin: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: solid ? colors.accent : colors.accent.withValues(alpha: 0.18),
        ),
      ),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Text(
              '$value',
              style: TextStyle(
                color: foreground,
                fontWeight: FontWeight.w800,
                fontSize: value >= 1000 ? 22 : 26,
                letterSpacing: -0.5,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
