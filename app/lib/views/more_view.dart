import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/session.dart';
import '../core/api.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'misc_views.dart';
import 'tasks_view.dart';

class MoreView extends StatelessWidget {
  const MoreView({super.key});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = Session.to;
    final u = s.user.value ?? {};
    final dark = Theme.of(context).brightness == Brightness.dark;
    Widget item(IconData i, String label, VoidCallback onTap, {Color? color}) => ListTile(
          leading: Container(width: 38, height: 38, decoration: BoxDecoration(color: color ?? p.track, shape: BoxShape.circle),
              child: Icon(i, size: 19, color: color == null ? p.text : const Color(0xFF1A1D16))),
          title: Text(label), trailing: const Icon(Icons.chevron_right_rounded), onTap: onTap,
        );
    return AppPage(
      title: 'more'.tr,
      back: false,
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, navClearance), children: [
        Glass(child: Row(children: [
          Avatar(u['name'] ?? '?', size: 56, ring: p.lime),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(u['name'] ?? '', style: Theme.of(context).textTheme.titleLarge),
            Text([(u['role'] as String? ?? '').replaceAll('_', ' '), u['scope_name'] ?? 'Uttar Pradesh'].join(' · '), style: TextStyle(color: p.muted)),
          ])),
        ])),
        const SizedBox(height: 12),
        Glass(padding: const EdgeInsets.symmetric(vertical: 6), child: Column(children: [
          if (s.isManager) ...[
            item(Icons.map_outlined, 'areas'.tr, () => Get.to(() => const AreaBrowser()), color: p.lime),
            item(Icons.checklist_rounded, 'Tasks', () => Get.to(() => const TasksView(standalone: true)), color: p.amber),
            item(Icons.leaderboard_outlined, 'performance'.tr, () => Get.to(() => const PerformanceView()), color: p.sky),
            item(Icons.insights_outlined, 'reports'.tr, () => Get.to(() => const ReportsView()), color: p.rose),
            item(Icons.badge_outlined, 'team'.tr, () => Get.to(() => const TeamView())),
          ],
          if (s.isEmployee) item(Icons.leaderboard_outlined, 'performance'.tr, () => Get.to(() => const PerformanceView()), color: p.sky),
          item(Icons.account_balance_outlined, 'directory'.tr, () => Get.to(() => const DirectoryView())),
          item(Icons.notifications_none_rounded, 'notifications'.tr, () => Get.to(() => const NotificationsView())),
        ])),
        const SizedBox(height: 12),
        Glass(padding: const EdgeInsets.symmetric(vertical: 6), child: Column(children: [
          SwitchListTile(secondary: Icon(dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined), title: Text('dark_mode'.tr), value: dark,
              onChanged: (v) => s.setTheme(v ? ThemeMode.dark : ThemeMode.light)),
          ListTile(leading: const Icon(Icons.brightness_auto_outlined), title: const Text('Follow phone setting'),
              trailing: s.themeMode.value == ThemeMode.system ? Icon(Icons.check_rounded, color: p.lime) : null, onTap: () => s.setTheme(ThemeMode.system)),
          ListTile(leading: const Icon(Icons.translate_rounded), title: Text('language'.tr), onTap: () => s.setLang(s.lang.value == 'en' ? 'hi' : 'en')),
          ListTile(leading: const Icon(Icons.lock_outline_rounded), title: const Text('Change password'), onTap: () => _password()),
          ListTile(leading: Icon(Icons.logout_rounded, color: p.coral), title: Text('signout'.tr, style: TextStyle(color: p.coral)), onTap: s.signOut),
        ])),
        const SizedBox(height: 16),
        Center(child: Text(Api.i.baseUrl, style: TextStyle(color: p.muted, fontSize: 11))),
      ]),
    );
  }

  void _password() {
    final cur = TextEditingController(), next = TextEditingController();
    Get.dialog(AlertDialog(
      title: const Text('Change password'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: cur, obscureText: true, decoration: const InputDecoration(labelText: 'Current')),
        const SizedBox(height: 10),
        TextField(controller: next, obscureText: true, decoration: const InputDecoration(labelText: 'New (8+ characters)')),
      ]),
      actions: [
        TextButton(onPressed: Get.back, child: Text('cancel'.tr)),
        FilledButton(onPressed: () async {
          if (await guard(() => Api.i.post('/auth/password', {'current': cur.text, 'next': next.text})) != null) { Get.back(); toast('Password changed'); }
        }, child: Text('save'.tr)),
      ],
    ));
  }
}
