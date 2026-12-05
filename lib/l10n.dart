import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'l10n_auto.g.dart';
import 'l10n_strings.dart';

/// Çeviri sistemi.
/// - 7 dil elle çevrildi (l10n_strings.dart).
/// - Diğer bütün diller derleme sırasında otomatik çevrilir (l10n_auto.g.dart).
/// - Dil telefonun diline göre seçilir; çevirisi olmayan dilde İngilizce.
class L10n {
  static const fallbackCode = 'en';

  /// Şu an kullanılan dil anahtarı ('de', 'zh_Hant' gibi).
  static String code = fallbackCode;

  /// Android'in eski dil kodları.
  static const _legacy = {'iw': 'he', 'in': 'id', 'ji': 'yi'};

  /// Bu sürümde metni bulunan diller.
  static bool _has(String key) =>
      handCodes.contains(key) || autoStrings.containsKey(key);

  static Locale _localeOf(String key) => key == 'zh_Hant'
      ? const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant')
      : Locale(key);

  /// Uygulamanın gösterebildiği bütün diller (Flutter'ın desteklediklerinden).
  static List<Locale> get supportedLocales {
    final keys = <String>{
      ...handCodes,
      ...autoStrings.keys,
    }.where((k) => kMaterialSupportedLanguages.contains(k.split('_').first));
    return keys.map(_localeOf).toList();
  }

  static Locale get locale => _localeOf(code);

  /// Telefonun dilinden uygulama dilini seçer.
  static Locale resolve(Locale? device) =>
      resolveList([if (device != null) device]);

  /// Telefonun dil listesinden ilk desteklenen dili seçer (MaterialApp çağırır).
  static Locale resolveList(List<Locale>? device) {
    code = fallbackCode;
    for (final l in device ?? const <Locale>[]) {
      final lang = _legacy[l.languageCode] ?? l.languageCode;
      // Flutter'ın kendi metinleri olmayan dilde uygulama çöker: atla.
      if (!kMaterialSupportedLanguages.contains(lang)) continue;
      if (lang == 'zh' &&
          (l.scriptCode == 'Hant' ||
              const {'TW', 'HK', 'MO'}.contains(l.countryCode)) &&
          _has('zh_Hant')) {
        code = 'zh_Hant';
        break;
      }
      if (_has(lang)) {
        code = lang;
        break;
      }
    }
    return _localeOf(code);
  }

  /// Dil değişince yeniden çizilmek için build içinde çağrılır.
  static void watch(BuildContext context) => Localizations.localeOf(context);

  static String t(String key, [Map<String, Object>? args]) {
    final row = handStrings[key];
    final hand = handCodes.indexOf(code);
    String? s = (row != null && hand >= 0) ? row[hand] : null;
    s ??= autoStrings[code]?[key];
    s ??= row?[handCodes.indexOf(fallbackCode)];
    if (s == null) return key;
    var out = s;
    if (args != null) {
      args.forEach((k, v) => out = out.replaceAll('{$k}', '$v'));
    }
    return out;
  }
}

String tr(String key, [Map<String, Object>? args]) => L10n.t(key, args);
