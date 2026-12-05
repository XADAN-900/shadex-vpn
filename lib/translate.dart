import 'dart:convert';

import 'package:http/http.dart' as http;

/// Anahtar gerektirmeyen metin çeviri servisi (Qyriptalk'taki ile aynı uç).
/// Google'ın herkese açık çeviri ucunu kullanır:
/// https://translate.googleapis.com/translate_a/single
class Translate {
  static const _endpoint =
      'https://translate.googleapis.com/translate_a/single';

  /// [text]'i [target] diline çevirir. Hata olursa null.
  static Future<String?> translate(
    String text, {
    required String target,
    String source = 'en',
  }) async {
    if (text.trim().isEmpty) return text;
    try {
      // Uzun metinlerde adres sınırına takılmamak için POST kullanılır.
      final res = await http
          .post(
            Uri.parse('$_endpoint?client=gtx&sl=$source&tl=$target&dt=t'),
            headers: const {
              'Content-Type':
                  'application/x-www-form-urlencoded; charset=utf-8',
            },
            body: 'q=${Uri.encodeQueryComponent(text)}',
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(utf8.decode(res.bodyBytes)) as List;
      final sb = StringBuffer();
      for (final seg in (data[0] as List)) {
        if (seg is List && seg.isNotEmpty && seg[0] != null) sb.write(seg[0]);
      }
      return sb.toString();
    } catch (_) {
      return null;
    }
  }

  /// Birden çok tek satırlık metni tek istekte çevirir (satır satır).
  /// Satır sayısı tutmazsa null döner; çağıran tek tek dener.
  static Future<List<String>?> translateLines(
    List<String> lines, {
    required String target,
    String source = 'en',
  }) async {
    if (lines.isEmpty) return const [];
    final out = await translate(lines.join('\n'), target: target, source: source);
    if (out == null) return null;
    final parts = out.split('\n');
    if (parts.length != lines.length) return null;
    return parts.map((p) => p.trim()).toList();
  }
}
