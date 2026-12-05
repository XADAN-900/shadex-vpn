import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_page.dart';
import 'l10n.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  // Daha önce gelen çeviriler: uygulama telefonun dilinde anında açılsın.
  try {
    final prefs = await SharedPreferences.getInstance()
        .timeout(const Duration(seconds: 5));
    await L10n.init(prefs);
  } catch (_) {}
  runApp(const ShadeXApp());
}

class ShadeXApp extends StatelessWidget {
  const ShadeXApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ShadeX VPN',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      // Dil telefonun dilidir; uygulama metinleri her dile çevrilir.
      supportedLocales: L10n.supportedLocales,
      localeListResolutionCallback: (locales, supported) =>
          L10n.resolveList(locales),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        Widget app = MediaQuery(
          // Çok büyük sistem yazı boyutunda düzen bozulmasın.
          data: mq.copyWith(
            textScaler: mq.textScaler.clamp(
              minScaleFactor: 0.85,
              maxScaleFactor: 1.15,
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
        // Flutter'ın tanımadığı sağdan sola dillerde (Yidiş, Sindhi...)
        // yönü biz veriyoruz.
        if (!L10n.flutterSupports && L10n.isRtl) {
          app = Directionality(textDirection: TextDirection.rtl, child: app);
        }
        // Çeviri geldikçe bütün ekranlar yenilensin.
        return L10nScope(child: app);
      },
      home: const HomePage(),
    );
  }
}
