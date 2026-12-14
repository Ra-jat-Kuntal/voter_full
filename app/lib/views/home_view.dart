import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/session.dart';
import '../core/api.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'contacts_view.dart';
import 'complaints_view.dart';
import 'areas_view.dart';
import 'misc_views.dart';
import 'tasks_view.dart';
import 'calendar_view.dart';

class _Bell extends StatelessWidget {
  const _Bell();
  @override
  Widget build(BuildContext context) => Obx(() => RoundButton(
        icon: Icons.notifications_none_rounded, badge: Session.to.unread.value,
        onTap: () async { await Get.to(() => const NotificationsView()); Session.to.refreshUnread(); },
      ));
}

/// Manager dashboard (super admin / admin).
class HomeView extends StatefulWidget {
  const HomeView({super.key});
  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> {
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = Session.to;
    return AppPage(
      title: 'home'.tr,
      back: false,
      action: const _Bell(),
      body: Loader<Map<String, dynamic>>(
        load: () async => Map<String, dynamic>.from(await Api.i.get('/dashboard')),
        builder: (c, d, reload) {
          final t = d['totals'];
          final pending = (t['complaints_pending'] ?? 0) as num, resolved = (t['complaints_resolved'] ?? 0) as num;
          final total = pending + resolved;
          final byArea = List<Map>.from(d['by_area'] ?? []);
          final maxArea = byArea.fold<num>(1, (m, a) => a['contacts'] > m ? a['contacts'] : m);
          return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, navClearance), children: [
            GestureDetector(
              onTap: () => Get.to(() => const ContactsView(standalone: true)),
              child: AbsorbPointer(child: SearchBox(hint: 'search'.tr, onChanged: (_) {})),
            ),
            const SizedBox(height: 12),
            Text('${s.user.value?['name'] ?? ''} · ${s.user.value?['scope_name'] ?? 'Uttar Pradesh'}', style: TextStyle(color: p.muted)),
            const SizedBox(height: 12),
            MetricCard(
              label: 'total_contacts'.tr, value: t['contacts'],
              onTap: () => Get.to(() => const ContactsView(standalone: true)),
              footer: TickTrack(label: '+${fmtNum(t['new_this_week'])} ${'new_week'.tr.toLowerCase()}', value: '${fmtNum(t['villages'])} ${'villages'.tr}',
                  ratio: t['contacts'] == 0 ? 0 : (t['new_this_week'] / t['contacts']).clamp(.25, .6)),
            ),
            const SizedBox(height: 12),
            MetricCard(
              label: 'complaints'.tr, value: pending, icon: Icons.report_outlined,
              badge: '${fmtNum(t['complaints_overdue'])} ${'overdue'.tr}', badgeColor: p.coral,
              onTap: () => Get.to(() => const ComplaintsView(standalone: true)),
              footer: SegmentBar(ratio: total == 0 ? 0 : resolved / total, label: '${total == 0 ? 0 : (resolved * 100 / total).round()}% ${'resolved'.tr}'),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: _MiniStat(icon: Icons.cake_outlined, color: p.amber, value: t['birthdays_today'], label: 'birthdays'.tr,
                  onTap: () => Get.to(() => const ContactsView(standalone: true, preset: {'birthday': 'today'})))),
              const SizedBox(width: 12),
              Expanded(child: _MiniStat(icon: Icons.favorite_border_rounded, color: p.rose, value: t['anniversaries_today'], label: 'anniversaries'.tr,
                  onTap: () => Get.to(() => const ContactsView(standalone: true, preset: {'anniversary': 'today'})))),
              const SizedBox(width: 12),
              Expanded(child: _MiniStat(icon: Icons.badge_outlined, color: p.sky, value: t['team'], label: 'team'.tr,
                  onTap: () => Get.to(() => const PerformanceView()))),
            ]),
            SectionTitle('by_area'.tr),
            Glass(
              child: byArea.isEmpty
                  ? const Empty()
                  : Column(children: [
                      for (final a in byArea)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: InkWell(
                            onTap: () => Get.to(() => AreaBrowser(rootId: a['id'], rootName: a['name'], rootLevel: a['level'])),
                            child: Row(children: [
                              SizedBox(width: 110, child: Text(a['name'], overflow: TextOverflow.ellipsis)),
                              Expanded(child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: LinearProgressIndicator(value: a['contacts'] / maxArea, minHeight: 10, backgroundColor: p.track, color: p.lime),
                              )),
                              SizedBox(width: 64, child: Text(fmtNum(a['contacts']), textAlign: TextAlign.right, style: TextStyle(color: p.muted))),
                            ]),
                          ),
                        ),
                    ]),
            ),
            if ((d['upcoming_events'] as List).isNotEmpty) ...[
              SectionTitle('upcoming'.tr),
              for (final e in d['upcoming_events']) EventTile(e),
            ],
            SectionTitle('activity'.tr),
            Glass(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(children: [
                for (final a in d['activity'])
                  ListTile(contentPadding: EdgeInsets.zero, dense: true, leading: Avatar(a['by'] ?? '?', size: 34),
                      title: Text('${a['by'] ?? ''} ${a['action']}'), trailing: Text(ago(a['created_at']), style: TextStyle(color: p.muted))),
              ]),
            ),
          ]);
        },
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final IconData icon;
  final Color color;
  final dynamic value;
  final String label;
  final VoidCallback? onTap;
  const _MiniStat({required this.icon, required this.color, required this.value, required this.label, this.onTap});
  @override
  Widget build(BuildContext context) => Glass(
        onTap: onTap, padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 34, height: 34, decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: Icon(icon, size: 18, color: const Color(0xFF1A1D16))),
          const SizedBox(height: 10),
          Text(fmtNum(value), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
          Text(label, style: TextStyle(color: context.pal.muted, fontSize: 12), overflow: TextOverflow.ellipsis),
        ]),
      );
}

/// Employee dashboard: only their own work.
class EmployeeHome extends StatelessWidget {
  const EmployeeHome({super.key});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppPage(
      title: 'my_work'.tr,
      back: false,
      action: const _Bell(),
      body: Loader<List>(
        load: () async => [await Api.i.get('/dashboard'), await Api.i.get('/tasks', {'when': 'today'})],
        builder: (c, data, reload) {
          final m = data[0]['mine'];
          final perf = data[0]['performance'];
          final rate = perf?['completion_rate'];
          return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, navClearance), children: [
            MetricCard(
              label: '${'done'.tr} · ${'completion'.tr}', value: perf?['completed'] ?? 0, badge: rate == null ? '–' : '$rate%',
              footer: SegmentBar(ratio: (rate ?? 0) / 100, color: p.lime,
                  label: '${fmtNum(perf?['assigned'] ?? 0)} ${'assigned'.tr}'),
            ),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 1.45,
              children: [
                _MiniStat(icon: Icons.today_outlined, color: p.lime, value: m['today'], label: 'today'.tr,
                    onTap: () => Get.to(() => const TasksView(standalone: true, initialTab: 'today'))),
                _MiniStat(icon: Icons.warning_amber_rounded, color: p.coral, value: m['overdue'], label: 'overdue'.tr,
                    onTap: () => Get.to(() => const TasksView(standalone: true, initialTab: 'overdue'))),
                _MiniStat(icon: Icons.report_outlined, color: p.amber, value: m['open_complaints'], label: 'complaints'.tr,
                    onTap: () => Get.to(() => const ComplaintsView(standalone: true))),
                _MiniStat(icon: Icons.phone_callback_outlined, color: p.sky, value: m['follow_ups_due'], label: 'pending_follow_ups'.tr,
                    onTap: () => Get.to(() => const ComplaintsView(standalone: true, initialTab: 'followup'))),
              ],
            ),
            SectionTitle('today'.tr, trailing: Text('${(data[1] as List).length}', style: TextStyle(color: p.muted))),
            if ((data[1] as List).isEmpty) const Glass(child: Empty(icon: Icons.task_alt_rounded)),
            for (final t in data[1]) TaskTile(t, onChanged: reload),
          ]);
        },
      ),
    );
  }
}
