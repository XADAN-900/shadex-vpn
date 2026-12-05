import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'l10n_strings.dart';
import 'translate.dart';

/// Çeviri sistemi (Qyriptalk'taki I18n ile aynı mantık).
///
/// - Dil telefonun dilidir; hangi dil olursa olsun.
/// - tr, en, fr, es, pt, ru, ar elle çevrildi (l10n_strings.dart).
/// - Diğer bütün dillerde metin önce İngilizce gösterilir, arka planda
///   translate.googleapis.com/translate_a/single ile çevrilir, kalıcı
///   önbelleğe yazılır ve ekran kendiliğinden yenilenir. Sonraki açılışlarda
///   çeviri anında gelir.
class L10n {
  static const fallbackCode = 'en';

  /// Şu anki uygulama dili ('de', 'ja', 'zh_Hant', 'pa_Arab'...).
  static String code = fallbackCode;

  /// Testlerde ağa çıkmamak için kapatılabilir.
  static bool autoTranslate = true;

  /// Yeni çeviri geldikçe artar; dinleyen ekranlar yenilenir.
  static final ValueNotifier<int> revision = ValueNotifier(0);

  static SharedPreferences? _prefs;

  /// İngilizce kaynak metin -> {dil: çeviri}
  static final Map<String, Map<String, String>> _cache = {};
  static final Set<String> _pending = {};
  static bool _scheduled = false;
  static bool _working = false;
  static Timer? _retry;

  /// Android'in eski dil kodları.
  static const _legacy = {'iw': 'he', 'in': 'id', 'ji': 'yi'};

  /// Sağdan sola yazılan diller.
  static const _rtl = {
    'ar', 'fa', 'he', 'ur', 'ps', 'ug', 'yi', 'sd', 'dv', 'ckb', 'nqo',
    'ks', 'syr', 'bal', 'prs', 'arc', 'ku',
  };

  static String get _lang => code.split('_').first;
  static bool get isHand => handCodes.contains(code);
  static bool get isRtl =>
      _rtl.contains(_lang) || code.endsWith('_Arab') || code.endsWith('_Hebr');

  /// Flutter'ın kendi metinleri (düğme ipuçları vb.) bu dilde var mı?
  static bool get flutterSupports => kMaterialSupportedLanguages.contains(_lang);

  /// Kalıcı önbelleği yükler (uygulama açılırken bir kez).
  static Future<void> init(SharedPreferences? prefs) async {
    _prefs = prefs;
    final raw = prefs?.getString('i18nCache');
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map;
      m.forEach((k, v) => _cache[k as String] = Map<String, String>.from(v as Map));
    } catch (_) {}
  }

  /// Flutter'a bildirilen diller: Flutter'ın tanıdığı bütün diller.
  static List<Locale> get supportedLocales => [
        ...kMaterialSupportedLanguages.map(Locale.new),
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
      ];

  static Locale resolve(Locale? device) =>
      resolveList([if (device != null) device]);

  /// Telefonun dilinden uygulama dilini belirler (MaterialApp çağırır).
  /// Uygulama metinleri her dilde çevrilir; Flutter'ın tanımadığı dilde
  /// yalnızca Flutter'ın kendi küçük metinleri İngilizce kalır.
  static Locale resolveList(List<Locale>? device) {
    final previous = code;
    final l = (device == null || device.isEmpty) ? null : device.first;
    if (l == null) {
      code = fallbackCode;
    } else {
      final lang = _legacy[l.languageCode] ?? l.languageCode.toLowerCase();
      if (lang == 'zh') {
        final hant = l.scriptCode == 'Hant' ||
            const {'TW', 'HK', 'MO'}.contains(l.countryCode);
        code = hant ? 'zh_Hant' : 'zh';
      } else if (lang == 'pa' && l.scriptCode == 'Arab') {
        code = 'pa_Arab'; // Pencapça (Şahmukhi)
      } else {
        code = lang;
      }
    }
    if (code != previous) {
      // Flutter çizim yaparken değil, hemen ardından yenile.
      scheduleMicrotask(() => revision.value++);
    }
    _prefetch();

    if (!flutterSupports) return const Locale(fallbackCode);
    if (code == 'zh_Hant') {
      return const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant');
    }
    return Locale(_lang);
  }

  /// Dil ya da çeviri değişince yeniden çizilmek için build içinde çağrılır.
  static void watch(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<L10nScope>();
    Localizations.maybeLocaleOf(context);
  }

  static String t(String key, [Map<String, Object>? args]) {
    final row = handStrings[key];
    if (row == null) return key;
    final hand = handCodes.indexOf(code);
    String s;
    if (hand >= 0) {
      s = row[hand];
    } else {
      final en = row[handCodes.indexOf(fallbackCode)];
      final hit = _cache[en]?[code];
      if (hit != null) {
        s = hit;
      } else {
        _queue(key);
        s = en; // çeviri gelene kadar İngilizce
      }
    }
    if (args != null) {
      args.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
    }
    return s;
  }

  // ------------------------------------------------------------- arka plan

  /// Google'ın dil kodu.
  static String _google(String c) {
    switch (c) {
      case 'zh':
        return 'zh-CN';
      case 'zh_Hant':
        return 'zh-TW';
      case 'he':
        return 'iw';
      case 'jv':
        return 'jw';
      case 'fil':
        return 'tl';
      case 'nb':
      case 'nn':
        return 'no';
      case 'gsw':
        return 'de';
    }
    return c.replaceAll('_', '-');
  }

  static String _en(String key) =>
      handStrings[key]![handCodes.indexOf(fallbackCode)];

  /// Bu dilde çevirisi olmayan bütün metinleri kuyruğa alır.
  static void _prefetch() {
    if (isHand || !autoTranslate) return;
    for (final key in handStrings.keys) {
      if (_cache[_en(key)]?[code] == null) _pending.add(key);
    }
    _schedule();
  }

  static void _queue(String key) {
    if (!autoTranslate) return;
    _pending.add(key);
    _schedule();
  }

  static void _schedule() {
    if (_scheduled || _working || _pending.isEmpty) return;
    _scheduled = true;
    Timer(const Duration(milliseconds: 200), _flush);
  }

  static Future<void> _flush() async {
    _scheduled = false;
    if (_working) return;
    if (isHand || !autoTranslate) {
      _pending.clear();
      return;
    }
    _working = true;
    final lang = code;
    final target = _google(lang);
    final keys = _pending.toList();
    _pending.clear();
    var changed = false;
    var failed = false;

    void save(String key, String? translated, ProtectedText p) {
      final v = translated == null ? null : p.restore(translated);
      if (v != null) {
        (_cache[_en(key)] ??= {})[lang] = v;
        changed = true;
      }
    }

    try {
      final todo = keys.where((k) => _cache[_en(k)]?[lang] == null).toList();
      final single = todo.where((k) => !_en(k).contains('\n')).toList();
      final multi = todo.where((k) => _en(k).contains('\n')).toList();

      // Tek satırlıklar 40'arlı gruplar hâlinde tek istekte.
      for (var i = 0; i < single.length; i += 40) {
        if (code != lang) break;
        final group = single.skip(i).take(40).toList();
        final prot = [for (final k in group) ProtectedText(_en(k))];
        final res = await Translate.translateLines(
          [for (final p in prot) p.text],
          target: target,
        );
        if (res != null) {
          for (var j = 0; j < group.length; j++) {
            save(group[j], res[j], prot[j]);
          }
        } else {
          // Satır sayısı tutmadı ya da hata: tek tek dene.
          for (var j = 0; j < group.length; j++) {
            final r = await Translate.translate(prot[j].text, target: target);
            if (r == null) failed = true;
            save(group[j], r, prot[j]);
          }
        }
        if (changed && code == lang) {
          _persist();
          revision.value++; // gelenleri hemen göster
          changed = false;
        }
      }
      for (final k in multi) {
        if (code != lang) break;
        final p = ProtectedText(_en(k));
        final r = await Translate.translate(p.text, target: target);
        if (r == null) failed = true;
        save(k, r, p);
      }
    } finally {
      _working = false;
    }

    if (changed && code == lang) {
      _persist();
      revision.value++;
    }
    if (failed) {
      // İnternet yoksa ya da Google cevap vermediyse 30 sn sonra tekrar.
      _retry?.cancel();
      _retry = Timer(const Duration(seconds: 30), _prefetch);
    }
    _schedule(); // bu arada başka dil/metin istendiyse
  }

  static void _persist() {
    try {
      // Artık kullanılmayan metinleri at.
      final live = {for (final k in handStrings.keys) _en(k)};
      _cache.removeWhere((src, _) => !live.contains(src));
      _prefs?.setString('i18nCache', jsonEncode(_cache));
    } catch (_) {}
  }
}

String tr(String key, [Map<String, Object>? args]) => L10n.t(key, args);

/// Çeviri gelince altındaki ekranları yeniler (MaterialApp builder'ında).
class L10nScope extends InheritedNotifier<ValueNotifier<int>> {
  L10nScope({super.key, required super.child})
      : super(notifier: L10n.revision);
}

/// {n} gibi yer tutucuları çeviride bozulmasın diye {0}, {1} yapar,
/// sonra geri koyar. Yer tutucu kaybolduysa çeviri reddedilir.
class ProtectedText {
  ProtectedText(String source) {
    text = source.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) {
      names.add(m[1]!);
      return '{${names.length - 1}}';
    });
  }

  final List<String> names = [];
  late final String text;

  String? restore(String translated) {
    var t = translated.trim();
    if (t.isEmpty) return null;
    t = t.replaceAllMapped(RegExp(r'\{\s*(\d+)\s*\}'), (m) => '{${m[1]}}');
    final found = RegExp(r'\{(\d+)\}')
        .allMatches(t)
        .map((m) => int.parse(m[1]!))
        .toList()
      ..sort();
    if (found.length != names.length) return null;
    for (var i = 0; i < found.length; i++) {
      if (found[i] != i) return null;
    }
    return t.replaceAllMapped(
      RegExp(r'\{(\d+)\}'),
      (m) => '{${names[int.parse(m[1]!)]}}',
    );
  }
}
