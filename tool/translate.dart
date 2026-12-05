// Uygulama metinlerini derleme sırasında bütün dillere otomatik çevirir.
//
// Kaynak: lib/l10n_strings.dart içindeki İngilizce metinler.
// Çıktı:  lib/l10n_auto.g.dart
// Kullanım (proje kökünde): dart run tool/translate.dart
//
// Elle çevrilmiş 7 dil (tr, en, fr, es, pt, ru, ar) çevrilmez, olduğu gibi
// kalır. {n} gibi yer tutucular korunur; bozulan çeviri atılır (o metin
// uygulamada İngilizce görünür). Hiçbir dil çevrilemezse mevcut dosyaya
// dokunulmaz, derleme yine de devam eder.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shadex_vpn/l10n_strings.dart';

/// Uygulama dil anahtarı -> Google Çeviri dil kodu.
/// Liste Flutter'ın desteklediği dillerdir (kMaterialSupportedLanguages).
const targets = <String, String>{
  'af': 'af', 'am': 'am', 'as': 'as', 'az': 'az', 'be': 'be', 'bg': 'bg',
  'bn': 'bn', 'bo': 'bo', 'bs': 'bs', 'ca': 'ca', 'cs': 'cs', 'cy': 'cy',
  'da': 'da', 'de': 'de', 'el': 'el', 'et': 'et', 'eu': 'eu', 'fa': 'fa',
  'fi': 'fi', 'fil': 'tl', 'ga': 'ga', 'gl': 'gl', 'gsw': 'de', 'gu': 'gu',
  'he': 'iw', 'hi': 'hi', 'hr': 'hr', 'hu': 'hu', 'hy': 'hy', 'id': 'id',
  'is': 'is', 'it': 'it', 'ja': 'ja', 'ka': 'ka', 'kk': 'kk', 'km': 'km',
  'kn': 'kn', 'ko': 'ko', 'ky': 'ky', 'lo': 'lo', 'lt': 'lt', 'lv': 'lv',
  'mk': 'mk', 'ml': 'ml', 'mn': 'mn', 'mr': 'mr', 'ms': 'ms', 'my': 'my',
  'nb': 'no', 'ne': 'ne', 'nl': 'nl', 'no': 'no', 'or': 'or', 'pa': 'pa',
  'pl': 'pl', 'ps': 'ps', 'ro': 'ro', 'si': 'si', 'sk': 'sk', 'sl': 'sl',
  'sq': 'sq', 'sr': 'sr', 'sv': 'sv', 'sw': 'sw', 'ta': 'ta', 'te': 'te',
  'th': 'th', 'tl': 'tl', 'ug': 'ug', 'uk': 'uk', 'ur': 'ur', 'uz': 'uz',
  'vi': 'vi', 'zh': 'zh-CN', 'zh_Hant': 'zh-TW', 'zu': 'zu',
};

final _placeholder = RegExp(r'\{(\w+)\}');
final _protected = RegExp(r'\{(\d+)\}');

Future<void> main() async {
  final en = handCodes.indexOf('en');
  final source = <String, String>{
    for (final e in handStrings.entries) e.key: e.value[en],
  };

  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..userAgent = 'Mozilla/5.0';
  final byGoogle = <String, Map<String, String>>{};
  final result = <String, Map<String, String>>{};
  final failed = <String>[];

  for (final entry in targets.entries) {
    final lang = entry.key;
    final google = entry.value;
    try {
      final table = byGoogle[google] ??= await _translateAll(
        client,
        source,
        google,
      );
      if (table.isEmpty) {
        failed.add(lang);
      } else {
        result[lang] = table;
        stdout.writeln('✓ $lang: ${table.length}/${source.length}');
      }
    } catch (e) {
      failed.add('$lang ($e)');
    }
  }
  client.close(force: true);

  if (result.isEmpty) {
    stderr.writeln('Hiçbir dil çevrilemedi; mevcut dosya korunuyor.');
    return;
  }
  _write(result);
  stdout.writeln('\nToplam ${result.length} dil çevrildi.');
  if (failed.isNotEmpty) {
    stdout.writeln('Çevrilemeyenler (İngilizce görünür): ${failed.join(', ')}');
  }
}

/// Bütün metinleri tek dile çevirir. Tek satırlıklar toplu gönderilir.
Future<Map<String, String>> _translateAll(
  HttpClient client,
  Map<String, String> source,
  String tl,
) async {
  final out = <String, String>{};
  final single = <String>[];
  final multi = <String>[];
  for (final e in source.entries) {
    (e.value.contains('\n') ? multi : single).add(e.key);
  }

  // Tek satırlıklar: ~2500 karakterlik gruplar, satır satır.
  var batch = <String>[];
  var size = 0;
  Future<void> flush() async {
    if (batch.isEmpty) return;
    final keys = batch;
    batch = [];
    size = 0;
    final protected = {for (final k in keys) k: _protect(source[k]!)};
    final joined = keys.map((k) => protected[k]!.text).join('\n');
    final translated = await _google(client, joined, tl);
    if (translated == null) return;
    final lines = translated.split('\n');
    if (lines.length == keys.length) {
      for (var i = 0; i < keys.length; i++) {
        final v = protected[keys[i]]!.restore(lines[i]);
        if (v != null) out[keys[i]] = v;
      }
    } else {
      // Satır sayısı tutmadı: tek tek çevir.
      for (final k in keys) {
        final t = await _google(client, protected[k]!.text, tl);
        final v = t == null ? null : protected[k]!.restore(t);
        if (v != null) out[k] = v;
      }
    }
  }

  for (final k in single) {
    if (size + source[k]!.length > 2500) await flush();
    batch.add(k);
    size += source[k]!.length + 1;
  }
  await flush();

  // Çok satırlıklar tek tek.
  for (final k in multi) {
    final p = _protect(source[k]!);
    final t = await _google(client, p.text, tl);
    final v = t == null ? null : p.restore(t);
    if (v != null) out[k] = v;
  }
  return out;
}

/// {n} gibi yer tutucuları {0}, {1} ile değiştirir (çeviride bozulmasın).
_Protected _protect(String s) {
  final names = <String>[];
  final text = s.replaceAllMapped(_placeholder, (m) {
    names.add(m[1]!);
    return '{${names.length - 1}}';
  });
  return _Protected(text, names);
}

class _Protected {
  _Protected(this.text, this.names);

  final String text;
  final List<String> names;

  /// Çeviriyi geri çevirir; yer tutucu kaybolduysa ya da bozulduysa null.
  String? restore(String translated) {
    var t = translated.trim();
    // Google bazen "{ 0 }" ya da "{0 }" yazar.
    t = t.replaceAllMapped(RegExp(r'\{\s*(\d+)\s*\}'), (m) => '{${m[1]}}');
    final found = _protected.allMatches(t).map((m) => int.parse(m[1]!)).toList();
    final want = List.generate(names.length, (i) => i);
    found.sort();
    if (found.length != want.length) return null;
    for (var i = 0; i < want.length; i++) {
      if (found[i] != want[i]) return null;
    }
    if (t.isEmpty) return null;
    return t.replaceAllMapped(_protected, (m) => '{${names[int.parse(m[1]!)]}}');
  }
}

/// Google Çeviri'nin ücretsiz uç noktası. Başarısızsa null.
Future<String?> _google(HttpClient client, String text, String tl) async {
  final uri = Uri.parse(
    'https://translate.googleapis.com/translate_a/single'
    '?client=gtx&sl=en&tl=$tl&dt=t',
  );
  for (var attempt = 0; attempt < 4; attempt++) {
    try {
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
        charset: 'utf-8',
      );
      req.write('q=${Uri.encodeQueryComponent(text)}');
      final res = await req.close().timeout(const Duration(seconds: 25));
      final body = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 25));
      if (res.statusCode == 200) {
        final data = jsonDecode(body);
        final segments = (data as List)[0] as List;
        final b = StringBuffer();
        for (final seg in segments) {
          final part = (seg as List)[0];
          if (part != null) b.write(part);
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
        return b.toString();
      }
      if (res.statusCode == 400) return null; // dil desteklenmiyor
    } catch (_) {
      // ağ hatası: tekrar dene
    }
    await Future<void>.delayed(Duration(seconds: 2 << attempt));
  }
  return null;
}

void _write(Map<String, Map<String, String>> result) {
  String q(String s) => jsonEncode(s).replaceAll(r'$', r'\$');
  final b = StringBuffer()
    ..writeln('// OTOMATİK ÜRETİLİR: tool/translate.dart '
        '(GitHub Actions derlemesinde).')
    ..writeln('// Elle düzenleme. Boşsa diğer dillerde İngilizce gösterilir.')
    ..writeln()
    ..writeln('const Map<String, Map<String, String>> autoStrings = {');
  final langs = result.keys.toList()..sort();
  for (final lang in langs) {
    b.writeln('  ${q(lang)}: {');
    final table = result[lang]!;
    final keys = table.keys.toList()..sort();
    for (final k in keys) {
      b.writeln('    ${q(k)}: ${q(table[k]!)},');
    }
    b.writeln('  },');
  }
  b.writeln('};');
  File('lib/l10n_auto.g.dart').writeAsStringSync(b.toString());
}
