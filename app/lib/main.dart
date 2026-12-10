import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'controllers/session.dart';
import 'core/i18n.dart';
import 'core/theme.dart';
import 'views/login_view.dart';
import 'views/shell_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final s = Get.put(Session(), permanent: true);
  await s.boot();
  runApp(const VoterCrmApp());
}

class VoterCrmApp extends StatelessWidget {
  const VoterCrmApp({super.key});
  @override
  Widget build(BuildContext context) {
    final s = Session.to;
    return Obx(() => GetMaterialApp(
          title: 'Voter CRM',
          debugShowCheckedModeBanner: false,
          translations: Strings(),
          locale: Locale(s.lang.value, 'IN'),
          fallbackLocale: const Locale('en', 'IN'),
          supportedLocales: const [Locale('en', 'IN'), Locale('hi', 'IN')],
          localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: s.themeMode.value,
          home: s.user.value == null ? const LoginView() : const ShellView(),
        ));
  }
}
