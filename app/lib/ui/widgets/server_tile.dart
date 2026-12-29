import 'package:flutter/material.dart';

import '../../src/rust/api.dart';
import '../../state/vpn_controller.dart';
import '../../theme/app_theme.dart';
import '../flags.dart';

class ServerTile extends StatelessWidget {
  const ServerTile({
    super.key,
    required this.node,
    required this.selected,
    required this.favorite,
    required this.ping,
    required this.onTap,
    required this.onFavorite,
    this.compact = false,
    this.speed,
    this.status,
  });

  final NodeDto node;
  final bool selected;
  final bool favorite;
  final int? ping;
  final VoidCallback onTap;
  final VoidCallback onFavorite;
  final bool compact;
  final double? speed;
  final NodeHealth? status;

  String? get _statusText {
    final s = status;
    if (s == null) return null;
    final t = s.at;
    final clock = '${t.hour.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}';
    final day = '${t.day.toString().padLeft(2, '0')}.'
        '${t.month.toString().padLeft(2, '0')}';
    if (s.ok) return '$day $clock · работал';
    final reason = s.error.isEmpty ? 'не отвечал' : s.error;
    final short = reason.length > 48 ? '${reason.substring(0, 48)}…' : reason;
    return '$day $clock · $short';
  }

  Color _pingColor(VisionColors colors) {
    final p = ping;
    if (p == null || p <= 0) return colors.muted;
    if (p < 90) return colors.accent;
    if (p < 200) return colors.warning;
    return colors.danger;
  }

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(
            horizontal: 11,
            vertical: compact ? 9 : 11,
          ),
          decoration: BoxDecoration(
            color: selected
                ? colors.accent.withValues(alpha: 0.10)
                : colors.surfaceAlt.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? colors.accent.withValues(alpha: 0.55)
                  : colors.border.withValues(alpha: 0.65),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 29,
                height: 29,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.border),
                ),
                child: Flags.build(node.name, 'emoji', size: 17),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected ? colors.accent : colors.text,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'VLESS · ${node.transport.toUpperCase()}'
                      '${speed == null ? '' : ' · ${speed!.toStringAsFixed(0)} Мбит/с'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.muted,
                        fontSize: 9,
                        letterSpacing: 0.25,
                      ),
                    ),
                    if (!compact && _statusText != null) ...[
                      const SizedBox(height: 1),
                      Text(
                        _statusText!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: status!.ok
                              ? colors.muted.withValues(alpha: 0.8)
                              : colors.danger.withValues(alpha: 0.85),
                          fontSize: 8.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (selected)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(
                    Icons.check_circle_rounded,
                    size: 15,
                    color: colors.accent,
                  ),
                ),
              Text(
                ping == null || ping! <= 0 ? '—' : '$ping мс',
                style: TextStyle(
                  color: _pingColor(colors),
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 2),
              InkResponse(
                onTap: onFavorite,
                radius: 17,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    favorite ? Icons.star_rounded : Icons.star_border_rounded,
                    size: 17,
                    color: favorite ? colors.warning : colors.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
