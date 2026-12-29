import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../theme/app_theme.dart';
import '../widgets/common.dart';

/// Classic snake on a square board. Swipe, arrow keys or the on-screen pad.
class SnakePage extends StatefulWidget {
  const SnakePage({super.key});

  @override
  State<SnakePage> createState() => _SnakePageState();
}

class _SnakePageState extends State<SnakePage> {
  static const _cols = 17;
  static const _rows = 17;
  static const _bestKey = 'game.snake.best';

  final _focus = FocusNode();
  final _random = Random();
  final List<Point<int>> _snake = [];
  late Point<int> _food;
  var _dir = const Point(1, 0);
  var _queued = const Point(1, 0);
  var _score = 0;
  var _best = 0;
  var _over = false;
  var _paused = false;
  var _started = false;
  Timer? _timer;
  Offset? _dragFrom;

  @override
  void initState() {
    super.initState();
    _loadBest();
    _reset();
  }

  Future<void> _loadBest() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _best = prefs.getInt(_bestKey) ?? 0);
  }

  void _reset() {
    _timer?.cancel();
    _snake
      ..clear()
      ..addAll(const [
        Point(8, 8),
        Point(7, 8),
        Point(6, 8),
      ]);
    _dir = const Point(1, 0);
    _queued = _dir;
    _score = 0;
    _over = false;
    _paused = false;
    // Wait for the first input: starting the clock immediately gave the player
    // about a second before the snake reached the wall, which read as "broken".
    _started = false;
    _spawnFood();
  }

  void _begin() {
    if (_started || _over) return;
    _started = true;
    _startTimer();
    setState(() {});
  }

  void _startTimer() {
    _timer?.cancel();
    if (_over || _paused || !_started) return;
    // Speed ramps up from 190 ms to 95 ms as the snake grows.
    final ms = max(95, 190 - _snake.length * 2);
    _timer = Timer.periodic(Duration(milliseconds: ms), (_) => _step());
  }

  void _spawnFood() {
    final free = <Point<int>>[];
    for (var y = 0; y < _rows; y++) {
      for (var x = 0; x < _cols; x++) {
        final p = Point(x, y);
        if (!_snake.contains(p)) free.add(p);
      }
    }
    _food =
        free.isEmpty ? const Point(-1, -1) : free[_random.nextInt(free.length)];
  }

  void _turn(Point<int> next) {
    // Cannot reverse straight into the neck.
    if (next.x == -_dir.x && next.y == -_dir.y) return;
    _queued = next;
    _begin();
  }

  void _step() {
    _dir = _queued;
    final head = _snake.first;
    final next = Point(head.x + _dir.x, head.y + _dir.y);

    final hitWall =
        next.x < 0 || next.y < 0 || next.x >= _cols || next.y >= _rows;
    final hitSelf = _snake.contains(next) && next != _snake.last;
    if (hitWall || hitSelf) {
      _gameOver();
      return;
    }

    setState(() {
      _snake.insert(0, next);
      if (next == _food) {
        _score++;
        if (_score > _best) {
          _best = _score;
          SharedPreferences.getInstance()
              .then((p) => p.setInt(_bestKey, _best));
        }
        _spawnFood();
        _startTimer();
      } else {
        _snake.removeLast();
      }
    });
  }

  void _gameOver() {
    _timer?.cancel();
    setState(() {
      _over = true;
      if (_score > _best) {
        _best = _score;
        SharedPreferences.getInstance().then((p) => p.setInt(_bestKey, _best));
      }
    });
  }

  void _togglePause() {
    if (_over || !_started) {
      _reset();
      setState(() {});
      return;
    }
    setState(() => _paused = !_paused);
    if (_paused) {
      _timer?.cancel();
    } else {
      _startTimer();
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.keyW) {
      _turn(const Point(0, -1));
    } else if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.keyS) {
      _turn(const Point(0, 1));
    } else if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.keyA) {
      _turn(const Point(-1, 0));
    } else if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.keyD) {
      _turn(const Point(1, 0));
    } else if (key == LogicalKeyboardKey.space) {
      _togglePause();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // A drag is resolved once it travels far enough; velocity-based swipes were
  // unreliable on touchscreens inside a scrollable page and did nothing when
  // the finger stopped before release.
  void _dragStart(DragStartDetails details) {
    _dragFrom = details.localPosition;
  }

  void _dragUpdate(DragUpdateDetails details) {
    final from = _dragFrom;
    if (from == null) return;
    final delta = details.localPosition - from;
    if (delta.distance < 26) return;
    if (delta.dx.abs() > delta.dy.abs()) {
      _turn(Point(delta.dx > 0 ? 1 : -1, 0));
    } else {
      _turn(Point(0, delta.dy > 0 ? 1 : -1));
    }
    _dragFrom = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);

    return PageBody(
      back: true,
      title: 'Змейка',
      subtitle: 'Свайп, стрелки или кнопки',
      bottomPadding: 28,
      maxWidth: 560,
      scroll: false,
      trailing: IconButton(
        onPressed: _started ? _togglePause : null,
        tooltip: _paused ? 'Продолжить' : 'Пауза',
        icon: Icon(_paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
      ),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Pill(
                label: 'Счёт: $_score', active: true, icon: Icons.star_rounded),
            Pill(label: 'Рекорд: $_best', icon: Icons.emoji_events_rounded),
            Text(
              '${_snake.length} клеток',
              style: TextStyle(color: colors.muted, fontSize: 10),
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
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: colors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _SnakePainter(
                          snake: _snake,
                          food: _food,
                          accent: colors.accent,
                          accentAlt: colors.accentAlt,
                          background: colors.surface,
                          grid: colors.border,
                          text: colors.onAccent,
                          cols: _cols,
                          rows: _rows,
                        ),
                      ),
                    ),
                    if (!_started || _paused || _over)
                      Positioned.fill(
                        child: ColoredBox(
                          color: colors.background.withValues(alpha: 0.78),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(18),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _over
                                        ? Icons.sentiment_dissatisfied_rounded
                                        : _started
                                            ? Icons.pause_circle_outline_rounded
                                            : Icons.touch_app_rounded,
                                    size: 34,
                                    color: colors.accent,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    _over
                                        ? 'Игра окончена'
                                        : _started
                                            ? 'Пауза'
                                            : 'Готовы?',
                                    style: TextStyle(
                                      color: colors.text,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _over
                                        ? 'Счёт $_score · рекорд $_best'
                                        : _started
                                            ? 'Продолжите с того же места'
                                            : 'Свайп по полю или любая стрелка — старт',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: colors.muted,
                                      fontSize: 11,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  FilledButton.icon(
                                    onPressed: _over
                                        ? () {
                                            _reset();
                                            setState(() {});
                                          }
                                        : _started
                                            ? _togglePause
                                            : _begin,
                                    icon: Icon(
                                      _over
                                          ? Icons.refresh_rounded
                                          : Icons.play_arrow_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      _over
                                          ? 'Заново'
                                          : _started
                                              ? 'Продолжить'
                                              : 'Начать',
                                    ),
                                  ),
                                ],
                              ),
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
        const SizedBox(height: 16),
        Center(
          child: Column(
            children: [
              _PadButton(
                icon: Icons.keyboard_arrow_up_rounded,
                onTap: () => _turn(const Point(0, -1)),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _PadButton(
                    icon: Icons.keyboard_arrow_left_rounded,
                    onTap: () => _turn(const Point(-1, 0)),
                  ),
                  const SizedBox(width: 10),
                  _PadButton(
                    icon: Icons.keyboard_arrow_down_rounded,
                    onTap: () => _turn(const Point(0, 1)),
                  ),
                  const SizedBox(width: 10),
                  _PadButton(
                    icon: Icons.keyboard_arrow_right_rounded,
                    onTap: () => _turn(const Point(1, 0)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _started ? _togglePause : _begin,
                icon: Icon(
                  _started && !_paused
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 17,
                ),
                label: Text(
                  !_started
                      ? 'Начать'
                      : _paused
                          ? 'Продолжить'
                          : 'Пауза',
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: () {
                  _reset();
                  setState(() {});
                },
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Заново'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PadButton extends StatelessWidget {
  const _PadButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Material(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            width: 56,
            height: 44,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.border),
            ),
            child: Icon(icon, size: 26, color: colors.text),
          ),
        ),
      ),
    );
  }
}

class _SnakePainter extends CustomPainter {
  _SnakePainter({
    required this.snake,
    required this.food,
    required this.accent,
    required this.accentAlt,
    required this.background,
    required this.grid,
    required this.text,
    required this.cols,
    required this.rows,
  });

  final List<Point<int>> snake;
  final Point<int> food;
  final Color accent;
  final Color accentAlt;
  final Color background;
  final Color grid;
  final Color text;
  final int cols;
  final int rows;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = min(size.width / cols, size.height / rows);
    final ox = (size.width - cell * cols) / 2;
    final oy = (size.height - cell * rows) / 2;

    final gridPaint = Paint()
      ..color = grid.withValues(alpha: 0.18)
      ..strokeWidth = 0.6;
    for (var x = 1; x < cols; x++) {
      final dx = ox + x * cell;
      canvas.drawLine(Offset(dx, oy), Offset(dx, oy + rows * cell), gridPaint);
    }
    for (var y = 1; y < rows; y++) {
      final dy = oy + y * cell;
      canvas.drawLine(Offset(ox, dy), Offset(ox + cols * cell, dy), gridPaint);
    }

    if (food.x >= 0) {
      final center = Offset(
        ox + (food.x + 0.5) * cell,
        oy + (food.y + 0.5) * cell,
      );
      canvas.drawCircle(
        center,
        cell * 0.34,
        Paint()..color = accentAlt.withValues(alpha: 0.22),
      );
      canvas.drawCircle(center, cell * 0.2, Paint()..color = accentAlt);
    }

    for (var i = snake.length - 1; i >= 0; i--) {
      final p = snake[i];
      final rect = Rect.fromLTWH(
        ox + p.x * cell + cell * 0.08,
        oy + p.y * cell + cell * 0.08,
        cell * 0.84,
        cell * 0.84,
      );
      final t = snake.length == 1 ? 0.0 : i / (snake.length - 1);
      final color = Color.lerp(accent, accentAlt, t * 0.55)!;
      final paint = Paint()
        ..color = i == 0 ? accent : color.withValues(alpha: 0.85);
      final rrect = RRect.fromRectAndRadius(rect, Radius.circular(cell * 0.28));
      canvas.drawRRect(rrect, paint);
      if (i == 0) {
        final eye = Paint()..color = text;
        final cx = rect.center.dx;
        final cy = rect.center.dy;
        final d = cell * 0.17;
        canvas.drawCircle(Offset(cx - d, cy - d * 0.4), cell * 0.07, eye);
        canvas.drawCircle(Offset(cx + d, cy - d * 0.4), cell * 0.07, eye);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SnakePainter old) =>
      old.snake.length != snake.length ||
      old.food != food ||
      old.snake.first != snake.first ||
      old.accent != accent;
}
