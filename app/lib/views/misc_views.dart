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

// ---------------------------------------------------------------- areas & villages
class AreaBrowser extends StatefulWidget {
  final int? rootId;
  final String? rootName;
  const AreaBrowser({super.key, this.rootId, this.rootName});
  @override
  State<AreaBrowser> createState() => _AreaBrowserState();
}

class _AreaBrowserState extends State<AreaBrowser> {
  Key _k = UniqueKey();
  String _q = '';
  static const levels = ['District', 'City', 'Tehsil', 'Village'];

  Future<void> _add() async {
    final c = TextEditingController();
    final ok = await Get.dialog<bool>(AlertDialog(
      title: Text('add_areas'.tr),
      content: TextField(controller: c, maxLines: 8, decoration: InputDecoration(hintText: 'one_per_line'.tr)),
      actions: [TextButton(onPressed: () => Get.back(result: false), child: Text('cancel'.tr)), FilledButton(onPressed: () => Get.back(result: true), child: Text('save'.tr))],
    ));
    final names = c.text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (ok != true || names.isEmpty) return;
    final r = await guard(() => Api.i.post('/areas/bulk', {'parent_id': widget.rootId, 'names': names}));
    if (r != null) { toast('Added ${r['created']}, skipped ${r['skipped']}'); setState(() => _k = UniqueKey()); }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppPage(
      title: widget.rootName ?? 'areas'.tr,
      action: Session.to.isManager ? RoundButton(icon: Icons.add_rounded, tooltip: 'add_areas'.tr, onTap: _add) : null,
      body: Column(children: [
        SearchBox(hint: 'search_place'.tr, onChanged: (v) => setState(() => _q = v.toLowerCase())),
        const SizedBox(height: 8),
        Expanded(child: Loader<List>(
          key: _k,
          load: () async => await Api.i.get('/areas', {'parent_id': widget.rootId}),
          builder: (c, rows, reload) {
            final list = rows.where((a) => _q.isEmpty || (a['name'] as String).toLowerCase().contains(_q)).toList();
            final max = rows.fold<num>(1, (m, a) => a['contacts'] > m ? a['contacts'] : m);
            return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
              if (list.isEmpty) const Empty(icon: Icons.map_outlined),
              for (final a in list)
                Glass(
                  margin: const EdgeInsets.only(bottom: 10), radius: 22,
                  onTap: () => a['level'] == 3 ? Get.to(() => VillageProfile(id: a['id'])) : Get.to(() => AreaBrowser(rootId: a['id'], rootName: a['name'])),
                  child: Row(children: [
                    Container(width: 42, height: 42, decoration: BoxDecoration(color: a['level'] == 3 ? p.lime : p.sky, shape: BoxShape.circle),
                        child: Icon(a['level'] == 3 ? Icons.home_work_outlined : Icons.map_outlined, color: const Color(0xFF1A1D16), size: 20)),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(a['name'], style: const TextStyle(fontWeight: FontWeight.w500)),
                      const SizedBox(height: 6),
                      ClipRRect(borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(value: a['contacts'] / max, minHeight: 6, backgroundColor: p.track, color: p.amber)),
                    ])),
                    const SizedBox(width: 12),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(fmtNum(a['contacts']), style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(levels[a['level']], style: TextStyle(color: p.muted, fontSize: 11)),
                    ]),
                  ]),
                ),
            ]);
          },
        )),
      ]),
    );
  }
}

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
            if (prof.isNotEmpty)
              Glass(child: Wrap(spacing: 8, runSpacing: 8, children: [for (final e in prof.entries) Tag('${e.key}: ${e.value}', outline: true)])),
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
    final ok = await Get.bottomSheet<bool>(StatefulBuilder(builder: (context, set) => Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
      ]),
    )), isScrollControlled: true);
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
    final ok = await Get.bottomSheet<bool>(StatefulBuilder(builder: (context, set) => Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 24),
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
    )), isScrollControlled: true);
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
            Glass(margin: const EdgeInsets.only(bottom: 10), radius: 22, child: Row(children: [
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

// ---------------------------------------------------------------- reports
class ReportsView extends StatelessWidget {
  const ReportsView({super.key});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppPage(
      title: 'reports'.tr,
      body: Loader<Map>(
        load: () async => Map.from(await Api.i.get('/reports/summary')),
        builder: (context, r, reload) {
          final cats = List<Map>.from(r['complaints_by_category']);
          final maxC = cats.fold<num>(1, (m, c) => c['n'] > m ? c['n'] : m);
          return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
            Text('Last 30 days', style: TextStyle(color: p.muted)),
            const SizedBox(height: 10),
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
      ),
    );
  }
}
