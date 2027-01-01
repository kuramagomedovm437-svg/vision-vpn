import 'package:flutter/material.dart';

import '../../state/vpn_controller.dart';
import '../../theme/app_theme.dart';

/// Row for a virtual «AUTO» profile: emoji badge, title, protocol line,
/// live best latency and chevron. Mirrors the Happ-style server list.
class AutoModeTile extends StatelessWidget {
  const AutoModeTile({
    super.key,
    required this.mode,
    required this.ping,
    required this.protocol,
    required this.active,
    required this.running,
    required this.busy,
    required this.onTap,
  });

  final AutoMode mode;
  final int? ping;
  final String protocol;
  final bool active;
  final bool running;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final isActive = active && running;
    final p = ping;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: isActive
            ? colors.accent.withValues(alpha: 0.16)
            : colors.surfaceAlt.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: busy ? null : onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isActive
                    ? colors.accent.withValues(alpha: 0.7)
                    : colors.border.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF1747C7).withValues(alpha: 0.85),
                  ),
                  child: Text(
                    mode.emoji,
                    style: const TextStyle(fontSize: 19),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              mode.title,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.accent.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'AUTO',
                              style: TextStyle(
                                color: colors.accent,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        protocol,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.muted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  p == null || p <= 0 ? '—' : '$p мс',
                  style: TextStyle(
                    color: colors.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  busy && active
                      ? Icons.sync_rounded
                      : Icons.chevron_right_rounded,
                  color: colors.muted,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
