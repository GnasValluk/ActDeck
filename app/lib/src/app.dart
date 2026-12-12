import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'i18n/app_locale.dart';
import 'theme.dart';
import 'ui/home_page.dart';

class ActDeckApp extends StatelessWidget {
  const ActDeckApp({super.key, this.openOutput = false});

  /// Start with the fullscreen output window already open (`--output`).
  final bool openOutput;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppLocale.instance,
      builder: (context, _) => MaterialApp(
        title: 'ActDeck',
        debugShowCheckedModeBanner: false,
        theme: ActDeckTheme.dark(),
        locale: AppLocale.instance.locale,
        supportedLocales: const [Locale('vi'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: HomePage(openOutput: openOutput),
      ),
    );
  }
}
