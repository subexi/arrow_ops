import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    as flutter_localizations;

import 'app_shell.dart';
import 'app_theme.dart';

class ArrowOpsApp extends StatelessWidget {
  const ArrowOpsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Arrow Ops',
      debugShowCheckedModeBanner: false,
      theme: ArrowOpsTheme.light(),
      localizationsDelegates: const [
        ...GlobalMaterialLocalizations.delegates,
        // ignore: deprecated_member_use
        flutter_localizations.GlobalMaterialLocalizations.delegate,
        flutter_localizations.GlobalWidgetsLocalizations.delegate,
        // ignore: deprecated_member_use
        flutter_localizations.GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('de'), Locale('en')],
      home: const ArrowOpsShell(),
    );
  }
}
