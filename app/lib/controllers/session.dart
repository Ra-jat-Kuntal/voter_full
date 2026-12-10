import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/api.dart';

/// Signed-in user, theme mode and language.
class Session extends GetxController {
  static Session get to => Get.find();

  final user = Rxn<Map<String, dynamic>>();
  final themeMode = ThemeMode.system.obs;
  final lang = 'en'.obs;
  final unread = 0.obs;

  String get role => user.value?['role'] ?? '';
  bool get isEmployee => role == 'employee';
  bool get isManager => role == 'admin' || role == 'super_admin';
  bool get isSuper => role == 'super_admin';
  bool get canExport => isSuper || (user.value?['can_export'] == true);
  int get id => user.value?['id'] ?? 0;

  Future<void> boot() async {
    final sp = await SharedPreferences.getInstance();
    themeMode.value = ThemeMode.values[sp.getInt('theme') ?? 0];
    lang.value = sp.getString('lang') ?? 'en';
    Get.updateLocale(Locale(lang.value, 'IN'));
    await Api.i.load();
    Api.i.onUnauthorized = () {
      if (user.value != null) signOut();
    };
    if (Api.i.token != null) {
      try {
        user.value = Map<String, dynamic>.from(await Api.i.get('/auth/me'));
      } catch (_) {
        await Api.i.setToken(null);
      }
    }
  }

  Future<void> signIn(String login, String password) async {
    final r = await Api.i.post('/auth/login', {'login': login, 'password': password});
    await Api.i.setToken(r['token']);
    user.value = Map<String, dynamic>.from(r['user']);
    if (user.value?['lang'] != null) setLang(user.value!['lang'], sync: false);
  }

  Future<void> signOut() async {
    await Api.i.setToken(null);
    user.value = null;
  }

  Future<void> setTheme(ThemeMode m) async {
    themeMode.value = m;
    Get.changeThemeMode(m);
    (await SharedPreferences.getInstance()).setInt('theme', m.index);
  }

  void toggleDark(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    setTheme(isDark ? ThemeMode.light : ThemeMode.dark);
  }

  Future<void> setLang(String l, {bool sync = true}) async {
    lang.value = l;
    Get.updateLocale(Locale(l, 'IN'));
    (await SharedPreferences.getInstance()).setString('lang', l);
    if (sync && user.value != null) Api.i.patch('/auth/me', {'lang': l}).catchError((_) => null);
  }

  Future<void> refreshUnread() async {
    try {
      unread.value = (await Api.i.get('/notifications', {'limit': 1}))['unread'] ?? 0;
    } catch (_) {}
  }
}
