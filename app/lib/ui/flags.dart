import 'package:flutter/material.dart';

/// Country flag helpers. Nodes usually carry a name like `🇩🇪 DE-Frankfurt`
/// or `DE #1`; we read the country code from either form.
class Flags {
  static const _palette = <String, Color>{
    'US': Color(0xFF1E88E5),
    'GB': Color(0xFF3949AB),
    'DE': Color(0xFF212121),
    'NL': Color(0xFFFB8C00),
    'FR': Color(0xFF1565C0),
    'FI': Color(0xFF00ACC1),
    'SE': Color(0xFFFDD835),
    'NO': Color(0xFFD32F2F),
    'PL': Color(0xFFE53935),
    'TR': Color(0xFFC62828),
    'RU': Color(0xFFEF6C00),
    'UA': Color(0xFFFDD835),
    'KZ': Color(0xFF00ACC1),
    'JP': Color(0xFFD81B60),
    'SG': Color(0xFFE53935),
    'HK': Color(0xFFAD1457),
    'KR': Color(0xFF3949AB),
    'IN': Color(0xFF43A047),
    'BR': Color(0xFF2E7D32),
    'CA': Color(0xFFC62828),
    'AU': Color(0xFF283593),
    'CH': Color(0xFFD32F2F),
    'AT': Color(0xFFD32F2F),
    'IT': Color(0xFF2E7D32),
    'ES': Color(0xFFEF6C00),
    'LV': Color(0xFF9E1B32),
    'LT': Color(0xFFF9A825),
    'EE': Color(0xFF1565C0),
    'MD': Color(0xFF1565C0),
    'AM': Color(0xFFAD1457),
  };

  static const _known = <String>{
    'US',
    'GB',
    'DE',
    'NL',
    'FR',
    'FI',
    'SE',
    'NO',
    'PL',
    'TR',
    'RU',
    'UA',
    'KZ',
    'JP',
    'SG',
    'HK',
    'KR',
    'IN',
    'BR',
    'CA',
    'AU',
    'CH',
    'AT',
    'IT',
    'ES',
    'LV',
    'LT',
    'EE',
    'MD',
    'AM',
    'BE',
    'DK',
    'CZ',
    'RO',
    'BG',
    'GR',
    'HU',
    'IE',
    'IS',
    'IL',
    'AE',
    'ZA',
    'MX',
    'AR',
    'CL',
    'ID',
    'MY',
    'TH',
    'VN',
    'PH',
    'TW',
    'NZ',
    'PT',
    'SK',
    'SI',
    'HR',
    'RS',
  };

  static final _emojiRunes = RegExp(r'[\u{1F1E6}-\u{1F1FF}]{2}', unicode: true);
  static final _upperPair = RegExp(r'(?<![A-Za-z])([A-Z]{2})(?![A-Za-z])');

  /// Two-letter ISO code guessed from the node name, or null.
  static String? codeFromName(String name) {
    for (final m in _upperPair.allMatches(name)) {
      final code = m.group(1)!;
      if (_known.contains(code)) return code;
    }
    // Emoji flags only (no plain code): convert regional indicators back.
    final emoji = _emojiRunes.firstMatch(name);
    if (emoji != null) {
      final units = emoji.group(0)!.runes.toList();
      final a = String.fromCharCode(units[0] - 0x1F1E6 + 0x41);
      final b = String.fromCharCode(units[1] - 0x1F1E6 + 0x41);
      return '$a$b';
    }
    return null;
  }

  /// Unicode regional-indicator flag for a code.
  static String emoji(String? code) {
    if (code == null || code.length != 2) return '🌐';
    const base = 0x1F1E6;
    final a = base + (code.codeUnitAt(0) - 0x41);
    final b = base + (code.codeUnitAt(1) - 0x41);
    return String.fromCharCodes([a, b]);
  }

  static Color color(String? code) => _palette[code] ?? const Color(0xFF546E7A);

  /// One of the two supported renderings: unicode emoji or a colored badge.
  static Widget build(String name, String style, {double size = 22}) {
    final code = codeFromName(name);
    if (style == 'badge') {
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color(code),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          code ?? '??',
          style: TextStyle(
            fontSize: size * 0.42,
            fontWeight: FontWeight.w700,
            color: Colors.white,
            letterSpacing: -0.3,
          ),
        ),
      );
    }
    return Text(emoji(code), style: TextStyle(fontSize: size * 0.85));
  }
}
