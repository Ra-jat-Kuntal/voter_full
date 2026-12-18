import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';
import '../controllers/session.dart';
import '../core/api.dart';
import '../core/file_helper.dart';
import '../core/pickers.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'calendar_view.dart';
import 'complaints_view.dart';
import 'contacts_view.dart';

// ---------------------------------------------------------------- notifications
class NotificationsView extends StatelessWidget {
  const NotificationsView({super.key});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final key = GlobalKey();
    return AppPage(
      title: 'notifications'.tr,
      action: RoundButton(icon: Icons.done_all_rounded, tooltip: 'mark_all_read'.tr, onTap: () async {
        await guard(() => Api.i.post('/notifications/read-all'));
        Session.to.unread.value = 0;
        Get.back();
      }),
      body: Loader<Map>(
        key: key,
        load: () async => Map.from(await Api.i.get('/notifications', {'limit': 100})),
        builder: (c, d, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
          if ((d['rows'] as List).isEmpty) const Empty(icon: Icons.notifications_off_outlined),
          for (final n in d['rows'])
            Glass(
              margin: const EdgeInsets.only(bottom: 10), radius: 22,
              color: n['read_at'] == null ? null : p.glass.withValues(alpha: .4),
              onTap: () async {
                await guard(() => Api.i.post('/notifications/${n['id']}/read'));
                final link = n['link'] as String?;
                final m = RegExp(r'^/complaints/(\d+)').firstMatch(link ?? '');
                if (m != null) await Get.to(() => ComplaintDetail(id: int.parse(m.group(1)!)));
                if (link == '/contacts?birthday=today') await Get.to(() => const ContactsView(standalone: true, preset: {'birthday': 'today'}));
                reload();
              },
              child: Row(children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: n['read_at'] == null ? p.coral : Colors.transparent, shape: BoxShape.circle)),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(n['title'], style: const TextStyle(fontWeight: FontWeight.w500)),
                  if (n['body'] != null) Text(n['body'], style: TextStyle(color: p.muted, fontSize: 13)),
                ])),
                Text(ago(n['created_at']), style: TextStyle(color: p.muted, fontSize: 12)),
              ]),
            ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- performance
class PerformanceView extends StatefulWidget {
  const PerformanceView({super.key});
  @override
  State<PerformanceView> createState() => _PerformanceViewState();
}

class _PerformanceViewState extends State<PerformanceView> {
  late String _month = DateTime.now().toIso8601String().substring(0, 7);
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final now = DateTime.now();
    final months = [for (var i = 0; i < 6; i++) DateTime(now.year, now.month - i).toIso8601String().substring(0, 7)];
    return AppPage(
      title: 'performance'.tr,
      body: Column(children: [
        PillChips<String>(items: [for (final m in months) (m, m)], selected: _month, onSelect: (m) => setState(() => _month = m)),
        const SizedBox(height: 8),
        Expanded(child: Loader<Map>(
          key: ValueKey(_month),
          load: () async => Map.from(await Api.i.get('/reports/performance', {'month': _month})),
          builder: (c, d, reload) {
            final rows = List<Map>.from(d['rows'])..sort((a, b) => ((b['completion_rate'] ?? -1) as num).compareTo((a['completion_rate'] ?? -1) as num));
            return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
              if (rows.isEmpty) const Empty(icon: Icons.badge_outlined),
              if (rows.length >= 3) _podium(context, rows.take(3).toList()),
              if (Session.to.isManager) _DelayedTasks(),
              for (final r in rows)
                Glass(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Avatar(r['name'], size: 38),
                      const SizedBox(width: 10),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r['name'], style: const TextStyle(fontWeight: FontWeight.w500)),
                        Text(r['area'] ?? '', style: TextStyle(color: p.muted, fontSize: 12)),
                      ])),
                      Text(r['completion_rate'] == null ? '–' : '${r['completion_rate']}%', style: Theme.of(context).textTheme.titleLarge?.copyWith(color: p.text)),
                      if (r['previous']?['completion_rate'] != null && r['completion_rate'] != null) ...[
                        const SizedBox(width: 6),
                        Tag('${(r['completion_rate'] - r['previous']['completion_rate']) >= 0 ? '+' : ''}${(r['completion_rate'] - r['previous']['completion_rate']).toStringAsFixed(1)}',
                            color: (r['completion_rate'] - r['previous']['completion_rate']) >= 0 ? p.lime : p.coral),
                      ],
                    ]),
                    const SizedBox(height: 12),
                    SegmentBar(ratio: (r['completion_rate'] ?? 0) / 100, color: p.lime, label: '${r['completed']}/${r['assigned']}'),
                    const SizedBox(height: 10),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      Tag('${'assigned'.tr} ${r['assigned']}', outline: true),
                      Tag('${'follow_ups'.tr} ${r['follow_ups_done']}', color: p.sky),
                      Tag('${'pending'.tr} ${r['pending']}', color: p.amber),
                      if (r['missed_follow_ups'] > 0) Tag('${'missed'.tr} ${r['missed_follow_ups']}', color: p.coral),
                      if (r['delayed_without_reason'] > 0) Tag('No reason ${r['delayed_without_reason']}', color: p.rose),
                    ]),
                  ]),
                ),
            ]);
          },
        )),
      ]),
    );
  }

  /// "Best employee" podium from the reference.
  Widget _podium(BuildContext context, List<Map> top) {
    final p = context.pal;
    Widget person(Map r, int rank, double size, Color ring) => Column(mainAxisSize: MainAxisSize.min, children: [
          Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
            Avatar(r['name'], size: size, ring: ring),
            Positioned(bottom: -8, child: Container(width: 22, height: 22, alignment: Alignment.center,
                decoration: BoxDecoration(color: ring, shape: BoxShape.circle), child: Text('$rank', style: const TextStyle(fontSize: 11, color: Color(0xFF1A1D16))))),
          ]),
          const SizedBox(height: 14),
          Text((r['name'] as String).split(' ').first, style: const TextStyle(fontWeight: FontWeight.w500)),
          Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.star_rounded, size: 16, color: p.amber), Text(' ${r['completion_rate'] ?? '–'}%')]),
        ]);
    return Glass(
      margin: const EdgeInsets.only(bottom: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        person(top[1], 2, 62, p.lime),
        Padding(padding: const EdgeInsets.only(bottom: 26), child: person(top[0], 1, 80, p.amber)),
        person(top[2], 3, 62, p.coral),
      ]),
    );
  }
}

/// Overdue tasks across the team, with a button to ask the employee for the reason.
class _DelayedTasks extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return FutureBuilder(
      future: Api.i.get('/reports/delayed'),
      builder: (c, s) {
        final rows = (s.data as List?) ?? [];
        if (rows.isEmpty) return const SizedBox.shrink();
        return Glass(
          margin: const EdgeInsets.only(bottom: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Text('delayed'.tr, style: Theme.of(context).textTheme.titleMedium), const Spacer(), Tag('${rows.length}', color: p.coral)]),
            const SizedBox(height: 6),
            for (final t in rows.take(15))
              ListTile(
                contentPadding: EdgeInsets.zero, dense: true,
                title: Text(t['title']),
                subtitle: Text('${t['assignee']} · ${fmtDateTime(t['due_at'])}${t['delay_reason'] != null ? '\n${'delay_reason'.tr}: ${t['delay_reason']}' : ''}'),
                trailing: t['delay_reason'] != null ? Icon(Icons.check_rounded, color: p.lime) : TextButton(
                  onPressed: () async { if (await guard(() => Api.i.post('/tasks/${t['id']}/ask-reason')) != null) toast('${t['assignee']} ✓'); },
                  child: Text('ask_reason'.tr)),
              ),
          ]),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- call history
class CallHistoryView extends StatelessWidget {
  const CallHistoryView({super.key});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppPage(
      title: 'call_history'.tr,
      body: Loader<List>(
        load: () async => await Api.i.get('/calls', {'limit': 200}),
        builder: (c, rows, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
          if (rows.isEmpty) const Empty(icon: Icons.phone_disabled_outlined),
          for (final x in rows)
            Glass(margin: const EdgeInsets.only(bottom: 8), radius: 22,
              onTap: () => Get.to(() => ContactDetail(id: x['contact_id'])),
              child: Row(children: [
                Icon(x['direction'] == 'incoming' ? Icons.call_received_rounded : Icons.call_made_rounded, color: x['outcome'] == 'connected' ? p.lime : p.coral),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(x['contact_name'], style: const TextStyle(fontWeight: FontWeight.w500)),
                  Text('${(x['outcome'] as String).replaceAll('_', ' ')} · ${(x['duration_sec'] / 60).toStringAsFixed(1)} min · ${x['by']}${x['notes'] != null ? ' · ${x['notes']}' : ''}',
                      style: TextStyle(color: p.muted, fontSize: 12.5)),
                ])),
                Text(fmtDateTime(x['started_at']), style: TextStyle(color: p.muted, fontSize: 12)),
              ])),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- villages
class VillageProfile extends StatefulWidget {
  final int id;
  const VillageProfile({super.key, required this.id});
  @override
  State<VillageProfile> createState() => _VillageProfileState();
}

class _VillageProfileState extends State<VillageProfile> {
  String _works = 'completed';
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppPage(
      title: 'profile'.tr,
      body: Loader<Map>(
        load: () async => Map.from(await Api.i.get('/villages/${widget.id}')),
        builder: (context, v, reload) {
          final st = v['stats'], cc = v['complaint_counts'], prof = Map.from(v['profile'] ?? {});
          final works = v['works'][_works] as List;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
            Text((v['breadcrumb'] as List).map((b) => b['name']).join(' / '), style: TextStyle(color: p.muted)),
            const SizedBox(height: 4),
            Text(v['name'], style: Theme.of(context).textTheme.headlineLarge),
            const SizedBox(height: 12),
            MetricCard(
              label: 'total_contacts'.tr, value: st['contacts'], badge: '${st['with_mobile']} 📱',
              onTap: () => Get.to(() => ContactsView(standalone: true, preset: {'village_ids': [v['id']]})),
              footer: SegmentBar(ratio: st['contacts'] == 0 ? 0 : st['female'] / st['contacts'], color: p.rose,
                  label: '${st['male']} ${'male'.tr} · ${st['female']} ${'female'.tr}'),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: FilledButton.icon(icon: const Icon(Icons.person_add_alt_1_outlined), label: Text('add_contact'.tr),
                  onPressed: () async { if (await Get.to(() => ContactForm(village: {'id': v['id'], 'name': v['name']})) != null) reload(); })),
              if (Session.to.isManager) ...[
                const SizedBox(width: 10),
                Expanded(child: OutlinedButton.icon(icon: const Icon(Icons.edit_note_rounded), label: Text('edit_profile'.tr),
                    onPressed: () async { if (await _editProfile(v['id'], prof)) reload(); })),
              ],
            ]),
            const SizedBox(height: 12),
            Glass(child: Column(children: [
              for (final k in ['pradhan', 'population', 'pincode'])
                Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
                  SizedBox(width: 120, child: Text(k.tr, style: TextStyle(color: p.muted))), Expanded(child: Text('${prof[k] ?? '–'}')),
                ])),
              if (prof['notes'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${prof['notes']}')),
            ])),
            SectionTitle('complaints'.tr),
            Row(children: [
              for (final s in ['open', 'in_progress', 'resolved', 'closed'])
                Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: Glass(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(children: [
                    Text('${cc[s]}', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Container(width: 26, height: 5, decoration: BoxDecoration(color: statusColor(context, s), borderRadius: BorderRadius.circular(4))),
                    const SizedBox(height: 4),
                    Text(s.tr, style: TextStyle(color: p.muted, fontSize: 11), overflow: TextOverflow.ellipsis),
                  ]),
                ))),
            ]),
            const SizedBox(height: 10),
            for (final c in (v['complaints'] as List).take(5)) ComplaintTile({...c, 'village': v['name']}, onChanged: reload),
            SectionTitle('works'.tr, trailing: Session.to.isManager
                ? IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () async { if (await Get.to(() => WorkForm(villageId: v['id'])) != null) reload(); })
                : null),
            PillChips<String>(padding: EdgeInsets.zero,
                items: [('completed', '${'completed'.tr} ${(v['works']['completed'] as List).length}'), ('ongoing', '${'ongoing'.tr} ${(v['works']['ongoing'] as List).length}'),
                  ('proposed', '${'proposed'.tr} ${(v['works']['proposed'] as List).length}')],
                selected: _works, onSelect: (s) => setState(() => _works = s)),
            const SizedBox(height: 10),
            if (works.isEmpty) const Glass(child: Empty(icon: Icons.construction_outlined)),
            for (final w in works)
              Glass(
                margin: const EdgeInsets.only(bottom: 10), radius: 22,
                onTap: Session.to.isManager ? () async { if (await Get.to(() => WorkForm(villageId: v['id'], existing: w)) != null) reload(); } : null,
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(w['title'], style: const TextStyle(fontWeight: FontWeight.w500)),
                    Text([w['department'], if (w['budget'] != null) '₹${fmtNum(w['budget'])}', if (w['start_date'] != null) fmtDate(w['start_date'])].whereType<String>().join(' · '),
                        style: TextStyle(color: p.muted, fontSize: 12.5)),
                  ])),
                  if ((w['photos'] as List).isNotEmpty) Icon(Icons.photo_library_outlined, color: p.muted),
                ]),
              ),
            SectionTitle('events'.tr, trailing: Session.to.isManager
                ? IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () async {
                    if (await Get.to(() => EventForm(village: {'id': v['id'], 'name': v['name']})) != null) reload();
                  })
                : null),
            if ((v['meetings'] as List).isEmpty) const Glass(child: Empty(icon: Icons.event_busy_outlined)),
            for (final e in v['meetings']) EventTile({...e, 'village': null}, onChanged: reload),
          ]);
        },
      ),
    );
  }
}

Future<bool> _editProfile(int id, Map prof) async {
  final c = {for (final k in ['pradhan', 'population', 'pincode', 'notes']) k: TextEditingController(text: prof[k]?.toString() ?? '')};
  final ok = await showSheet<bool>(Builder(builder: (context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
    child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('edit_profile'.tr, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      for (final k in c.keys) Padding(padding: const EdgeInsets.only(bottom: 10), child: TextField(controller: c[k],
          keyboardType: k == 'population' || k == 'pincode' ? TextInputType.number : null, maxLines: k == 'notes' ? 3 : 1,
          decoration: InputDecoration(labelText: k.tr))),
      FilledButton(onPressed: () => Get.back(result: true), child: Text('save'.tr)),
    ])),
  )));
  if (ok != true) return false;
  final meta = {for (final e in c.entries) e.key: e.key == 'population' ? int.tryParse(e.value.text) : (e.value.text.trim().isEmpty ? null : e.value.text.trim())};
  return await guard(() => Api.i.patch('/areas/$id', {'meta': meta})) != null;
}

class WorkForm extends StatefulWidget {
  final int villageId;
  final Map? existing;
  const WorkForm({super.key, required this.villageId, this.existing});
  @override
  State<WorkForm> createState() => _WorkFormState();
}

class _WorkFormState extends State<WorkForm> {
  late final _title = TextEditingController(text: widget.existing?['title']);
  late final _dept = TextEditingController(text: widget.existing?['department']);
  late final _budget = TextEditingController(text: widget.existing?['budget']?.toString());
  late final _desc = TextEditingController(text: widget.existing?['description']);
  late String _status = widget.existing?['status'] ?? 'proposed';
  late final List<String> _photos = List<String>.from(widget.existing?['photos'] ?? []);

  @override
  Widget build(BuildContext context) => AppPage(
        title: 'works'.tr,
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
          SegmentedButton<String>(
            segments: [for (final s in ['proposed', 'ongoing', 'completed']) ButtonSegment(value: s, label: Text(s.tr))],
            selected: {_status}, onSelectionChanged: (s) => setState(() => _status = s.first),
          ),
          const SizedBox(height: 12),
          TextField(controller: _title, decoration: InputDecoration(labelText: 'title'.tr)),
          const SizedBox(height: 12),
          TextField(controller: _desc, maxLines: 3, decoration: InputDecoration(labelText: 'description'.tr)),
          const SizedBox(height: 12),
          TextField(controller: _dept, decoration: InputDecoration(labelText: 'department'.tr)),
          const SizedBox(height: 12),
          TextField(controller: _budget, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Budget (₹)')),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final u in _photos)
              ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.network(u, width: 80, height: 80, fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox(width: 80, height: 80, child: Icon(Icons.broken_image_outlined)))),
            OutlinedButton.icon(
              icon: const Icon(Icons.add_a_photo_outlined), label: const Text('Photo'),
              onPressed: () async {
                final f = (await FilePickerHelper.pickImage());
                if (f == null) return;
                final r = await guard(() => Api.i.upload('/uploads', f.$1, f.$2));
                if (r != null) setState(() => _photos.add(r['url']));
              },
            ),
          ]),
          const SizedBox(height: 20),
          FilledButton(onPressed: () async {
            final body = {
              'title': _title.text.trim(), 'status': _status, 'department': _dept.text.trim().isEmpty ? null : _dept.text.trim(),
              'budget': double.tryParse(_budget.text), 'description': _desc.text.trim().isEmpty ? null : _desc.text.trim(), 'photos': _photos,
            };
            final r = await guard(() => widget.existing == null
                ? Api.i.post('/works', {...body, 'village_id': widget.villageId})
                : Api.i.patch('/works/${widget.existing!['id']}', body));
            if (r != null) Get.back(result: r);
          }, child: Text('save'.tr)),
        ]),
      );
}

// ---------------------------------------------------------------- directory
class DirectoryView extends StatefulWidget {
  const DirectoryView({super.key});
  @override
  State<DirectoryView> createState() => _DirectoryViewState();
}

class _DirectoryViewState extends State<DirectoryView> {
  String _d = 'all';
  Key _k = UniqueKey();

  Future<void> _add() async {
    final name = TextEditingController(), dept = TextEditingController(), phone = TextEditingController();
    String des = 'DM';
    final ok = await showSheet<bool>(StatefulBuilder(builder: (context, set) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DropdownButtonFormField<String>(initialValue: des, decoration: const InputDecoration(labelText: 'Designation'),
            items: [for (final d in ['CM', 'Minister', 'MP', 'MLA', 'DM', 'ADM', 'SDM', 'SSP', 'SP', 'CO', 'CEO', 'BDO', 'Tehsildar', 'Other']) DropdownMenuItem(value: d, child: Text(d))],
            onChanged: (v) => set(() => des = v!)),
        const SizedBox(height: 10),
        TextField(controller: name, decoration: InputDecoration(labelText: 'name'.tr)),
        const SizedBox(height: 10),
        TextField(controller: dept, decoration: InputDecoration(labelText: 'department'.tr)),
        const SizedBox(height: 10),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: 'mobile'.tr)),
        const SizedBox(height: 16),
        FilledButton(onPressed: () => Get.back(result: true), child: Text('save'.tr)),
      ])),
    )));
    if (ok == true) {
      await guard(() => Api.i.post('/authorities', {'designation': des, 'name': name.text.trim(), 'department': dept.text.trim().isEmpty ? null : dept.text.trim(),
            'phone': phone.text.trim().isEmpty ? null : phone.text.trim(), 'verified': true}));
      setState(() => _k = UniqueKey());
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppPage(
      title: 'directory'.tr,
      action: Session.to.isManager ? RoundButton(icon: Icons.add_rounded, onTap: _add) : null,
      body: Column(children: [
        PillChips<String>(items: [for (final d in ['all', 'CM', 'DM', 'SDM', 'SSP', 'SP', 'CEO', 'Other']) (d, d == 'all' ? 'all'.tr : d)],
            selected: _d, onSelect: (v) => setState(() { _d = v; _k = UniqueKey(); })),
        const SizedBox(height: 8),
        Expanded(child: Loader<List>(
          key: _k,
          load: () async => await Api.i.get('/authorities', {if (_d != 'all') 'designation': _d}),
          builder: (c, rows, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
            if (rows.isEmpty) const Empty(icon: Icons.account_balance_outlined),
            for (final a in rows)
              Glass(margin: const EdgeInsets.only(bottom: 10), radius: 22, child: Row(children: [
                Container(width: 46, height: 46, alignment: Alignment.center, decoration: BoxDecoration(color: p.ink, shape: BoxShape.circle),
                    child: Text(a['designation'].toString().length > 3 ? a['designation'].toString().substring(0, 3) : a['designation'],
                        style: TextStyle(color: p.onInk, fontWeight: FontWeight.w600, fontSize: 12))),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(a['name'], style: const TextStyle(fontWeight: FontWeight.w500))),
                    if (a['verified'] == true) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.verified_rounded, size: 16, color: p.lime)),
                  ]),
                  Text([a['department'], a['area'], a['phone']].whereType<String>().join(' · '), style: TextStyle(color: p.muted, fontSize: 12.5)),
                  if (a['open_escalations'] > 0) Padding(padding: const EdgeInsets.only(top: 4), child: Tag('${a['open_escalations']} escalated', color: p.rose)),
                ])),
                if (a['phone'] != null) IconButton(icon: const Icon(Icons.call_outlined), onPressed: () => launchUrl(Uri(scheme: 'tel', path: a['phone']))),
              ])),
          ]),
        )),
      ]),
    );
  }
}

// ---------------------------------------------------------------- team
class TeamView extends StatefulWidget {
  const TeamView({super.key});
  @override
  State<TeamView> createState() => _TeamViewState();
}

class _TeamViewState extends State<TeamView> {
  Key _k = UniqueKey();

  Future<void> _add() async {
    final s = Session.to;
    final name = TextEditingController(), email = TextEditingController(), phone = TextEditingController(), pw = TextEditingController();
    String role = 'employee';
    Map? area;
    final ok = await showSheet<bool>(StatefulBuilder(builder: (context, set) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('add_member'.tr, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        if (s.isSuper) ...[
          SegmentedButton<String>(segments: const [ButtonSegment(value: 'admin', label: Text('Admin')), ButtonSegment(value: 'employee', label: Text('Employee'))],
              selected: {role}, onSelectionChanged: (v) => set(() => role = v.first)),
          const SizedBox(height: 10),
        ],
        TextField(controller: name, decoration: InputDecoration(labelText: 'name'.tr)),
        const SizedBox(height: 10),
        TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
        const SizedBox(height: 10),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: 'mobile'.tr)),
        const SizedBox(height: 10),
        TextField(controller: pw, decoration: const InputDecoration(labelText: 'Temporary password (8+ characters)')),
        const SizedBox(height: 10),
        PickerField(label: 'area'.tr, value: area?['name'], onTap: () async { final a = await pickArea(level: null, title: 'area'.tr); if (a != null) set(() => area = a); }),
        const SizedBox(height: 16),
        FilledButton(onPressed: () => Get.back(result: true), child: Text('save'.tr)),
      ])),
    )));
    if (ok != true || area == null) return;
    final r = await guard(() => Api.i.post('/users', {
          'name': name.text.trim(), 'email': email.text.trim().isEmpty ? null : email.text.trim(), 'phone': phone.text.trim().isEmpty ? null : phone.text.trim(),
          'password': pw.text, 'role': role, 'scope_area_id': area!['id'],
        }));
    if (r != null) setState(() => _k = UniqueKey());
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppPage(
      title: 'team'.tr,
      action: RoundButton(icon: Icons.person_add_alt_outlined, onTap: _add),
      body: Loader<List>(
        key: _k,
        load: () async => await Api.i.get('/users'),
        builder: (c, rows, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
          for (final u in rows)
            Glass(margin: const EdgeInsets.only(bottom: 10), radius: 22,
                onTap: () async { await Get.to(() => MemberDetail(id: u['id']), preventDuplicates: false); reload(); },
                child: Row(children: [
              Avatar(u['name'], size: 40),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(u['name'], style: const TextStyle(fontWeight: FontWeight.w500)),
                Text([(u['role'] as String).replaceAll('_', ' '), u['scope_name'], u['email'] ?? u['phone']].whereType<String>().join(' · '),
                    style: TextStyle(color: p.muted, fontSize: 12.5), overflow: TextOverflow.ellipsis),
              ])),
              if (u['role'] != 'super_admin')
                Switch(value: u['active'] == true, onChanged: (v) async { await guard(() => Api.i.patch('/users/${u['id']}', {'active': v})); reload(); }),
            ])),
        ]),
      ),
    );
  }
}

/// A team member's full details, workload and edit actions.
class MemberDetail extends StatefulWidget {
  final int id;
  const MemberDetail({super.key, required this.id});
  @override
  State<MemberDetail> createState() => _MemberDetailState();
}

class _MemberDetailState extends State<MemberDetail> {
  Key _k = UniqueKey();
  void _reload() => setState(() => _k = UniqueKey());

  Future<void> _edit(Map u) async {
    final s = Session.to;
    final name = TextEditingController(text: u['name']), email = TextEditingController(text: u['email'] ?? ''),
        phone = TextEditingController(text: u['phone'] ?? '');
    String role = u['role'];
    bool canExport = u['can_export'] == true;
    Map? area = u['scope_area_id'] == null ? null : {'id': u['scope_area_id'], 'name': u['scope_name']};
    final isSelf = u['id'] == s.user.value?['id'];
    final isSuperTarget = u['role'] == 'super_admin';
    final ok = await showSheet<bool>(StatefulBuilder(builder: (context, set) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('edit_member'.tr, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        if (s.isSuper && !isSuperTarget && !isSelf) ...[
          SegmentedButton<String>(segments: const [ButtonSegment(value: 'admin', label: Text('Admin')), ButtonSegment(value: 'employee', label: Text('Employee'))],
              selected: {role}, onSelectionChanged: (v) => set(() => role = v.first)),
          const SizedBox(height: 10),
        ],
        TextField(controller: name, decoration: InputDecoration(labelText: 'name'.tr)),
        const SizedBox(height: 10),
        TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: 'email'.tr)),
        const SizedBox(height: 10),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: 'mobile'.tr)),
        if (!isSuperTarget && !isSelf) ...[
          const SizedBox(height: 10),
          PickerField(label: 'area'.tr, value: area?['name'], onTap: () async {
            final a = await pickArea(level: null, title: 'area'.tr);
            if (a != null) set(() => area = a);
          }),
        ],
        if (s.isSuper && !isSuperTarget)
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('can_export'.tr), value: canExport, onChanged: (v) => set(() => canExport = v)),
        const SizedBox(height: 16),
        FilledButton(onPressed: () => Get.back(result: true), child: Text('save'.tr)),
      ])),
    )));
    if (ok != true) return;
    String? orNull(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final body = <String, dynamic>{
      'name': name.text.trim(), 'email': orNull(email), 'phone': orNull(phone),
      if (!isSuperTarget && area != null && area!['id'] != u['scope_area_id']) 'scope_area_id': area!['id'],
      if (s.isSuper && !isSuperTarget && !isSelf && role != u['role']) 'role': role,
      if (s.isSuper && !isSuperTarget && canExport != (u['can_export'] == true)) 'can_export': canExport,
    };
    if (await guard(() => Api.i.patch('/users/${u['id']}', body)) != null) { toast('Saved'); _reload(); }
  }

  Future<void> _resetPassword(Map u) async {
    final c = TextEditingController();
    final ok = await Get.dialog<bool>(AlertDialog(
      title: Text('reset_password'.tr),
      content: TextField(controller: c, autofocus: true, decoration: InputDecoration(labelText: 'new_password'.tr)),
      actions: [TextButton(onPressed: () => Get.back(result: false), child: Text('cancel'.tr)), FilledButton(onPressed: () => Get.back(result: true), child: Text('save'.tr))],
    ));
    if (ok != true) return;
    if (c.text.length < 8) { toast('new_password'.tr); return; }
    if (await guard(() => Api.i.patch('/users/${u['id']}', {'password': c.text})) != null) toast('Saved');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = Session.to;
    return Loader<Map>(
      key: _k,
      load: () async => Map.from(await Api.i.get('/users/${widget.id}')),
      builder: (context, u, reload) {
        final isSuperTarget = u['role'] == 'super_admin';
        final isSelf = u['id'] == s.user.value?['id'];
        final st = Map.from(u['stats'] ?? {});
        Widget row(String k, String? v) => v == null || v.isEmpty
            ? const SizedBox.shrink()
            : Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 120, child: Text(k.tr, style: TextStyle(color: p.muted))),
                Expanded(child: Text(v)),
              ]));
        return AppPage(
          title: u['name'],
          action: s.isSuper || !isSuperTarget ? RoundButton(icon: Icons.edit_outlined, tooltip: 'edit'.tr, onTap: () => _edit(u)) : null,
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
            Glass(child: Row(children: [
              Avatar(u['name'], size: 56),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(u['name'], style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  Tag((u['role'] as String).replaceAll('_', ' ')),
                  Tag(u['active'] == true ? 'active'.tr : 'disabled'.tr, outline: true, color: u['active'] == true ? null : p.coral),
                ]),
              ])),
              if (u['phone'] != null)
                RoundButton(icon: Icons.call_outlined, tooltip: 'call'.tr, onTap: () => launchUrl(Uri(scheme: 'tel', path: u['phone']))),
            ])),
            const SizedBox(height: 12),
            Glass(child: Column(children: [
              row('email', u['email']),
              row('mobile', u['phone']),
              row('area', u['scope_path']),
              if (!isSuperTarget) row('can_export', u['can_export'] == true ? 'yes'.tr : 'no'.tr),
              row('added_by', u['created_by_name']),
              row('joined', fmtDate(u['created_at'])),
            ])),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.5,
              children: [
                MetricCard(label: 'open_tasks'.tr, value: st['open_tasks'],
                    badge: (st['overdue_tasks'] ?? 0) > 0 ? '${st['overdue_tasks']} ${'overdue'.tr}' : null, badgeColor: p.coral),
                MetricCard(label: 'done_tasks'.tr, value: st['done_tasks']),
                MetricCard(label: 'open_complaints'.tr, value: st['open_complaints']),
                MetricCard(label: 'calls_30d'.tr, value: st['calls_30d']),
                MetricCard(label: 'contacts_added'.tr, value: st['contacts_added']),
              ],
            ),
            if (!isSuperTarget && !isSelf) ...[
              const SizedBox(height: 12),
              Glass(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: Column(children: [
                SwitchListTile(
                  title: Text('active'.tr), value: u['active'] == true,
                  onChanged: (v) async { if (await guard(() => Api.i.patch('/users/${u['id']}', {'active': v})) != null) _reload(); },
                ),
                ListTile(leading: const Icon(Icons.lock_reset_rounded), title: Text('reset_password'.tr), onTap: () => _resetPassword(u)),
              ])),
            ],
          ]),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- reports
class ReportsView extends StatefulWidget {
  const ReportsView({super.key});
  @override
  State<ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends State<ReportsView> {
  int _days = 30;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    String d(DateTime x) => x.toIso8601String().substring(0, 10);
    final now = DateTime.now();
    return AppPage(
      title: 'reports'.tr,
      body: Column(children: [
        PillChips<int>(items: const [(7, '7 days'), (14, '14 days'), (30, '30 days'), (90, '90 days'), (365, '1 year')], selected: _days,
            onSelect: (v) => setState(() => _days = v)),
        const SizedBox(height: 8),
        Expanded(child: Loader<Map>(
        key: ValueKey(_days),
        load: () async => Map.from(await Api.i.get('/reports/summary', {'from': d(now.subtract(Duration(days: _days))), 'to': d(now.add(const Duration(days: 1)))})),
        builder: (context, r, reload) {
          final cats = List<Map>.from(r['complaints_by_category']);
          final maxC = cats.fold<num>(1, (m, c) => c['n'] > m ? c['n'] : m);
          return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
            GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 1.5,
              children: [
                for (final (k, label, color) in [
                  ('new_contacts', 'New contacts', p.lime), ('complaints_received', 'Complaints received', p.amber),
                  ('complaints_resolved', 'Resolved', p.lime), ('complaints_pending', 'Pending', p.coral),
                  ('works_completed', 'Works completed', p.sky), ('works_ongoing', 'Works ongoing', p.amber),
                  ('events_held', 'Events held', p.rose), ('attendees', 'Attendees', p.sky),
                ])
                  Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(width: 22, height: 6, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4))),
                    const Spacer(),
                    Text(fmtNum(r[k]), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
                    Text(label, style: TextStyle(color: p.muted, fontSize: 12)),
                  ])),
              ]),
            SectionTitle('Complaints by category'),
            Glass(child: Column(children: [
              if (cats.isEmpty) const Empty(),
              for (final c in cats)
                Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [
                  SizedBox(width: 110, child: Text(c['category'], overflow: TextOverflow.ellipsis)),
                  Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(10),
                      child: LinearProgressIndicator(value: c['n'] / maxC, minHeight: 10, backgroundColor: p.track, color: p.amber))),
                  SizedBox(width: 40, child: Text('${c['n']}', textAlign: TextAlign.right)),
                ])),
            ])),
            SectionTitle('Villages with most complaints'),
            for (final v in r['top_villages'])
              Glass(margin: const EdgeInsets.only(bottom: 8), radius: 22, onTap: () => Get.to(() => VillageProfile(id: v['id'])),
                  child: Row(children: [Expanded(child: Text(v['name'])), Tag('${v['complaints']}', color: p.amber)])),
          ]);
        },
      )),
      ]),
    );
  }
}
