import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/session.dart';
import '../core/api.dart';
import '../core/pickers.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'contacts_view.dart';

class ComplaintsView extends StatefulWidget {
  final bool standalone;
  final String initialTab;
  const ComplaintsView({super.key, this.standalone = false, this.initialTab = 'active'});
  @override
  State<ComplaintsView> createState() => _ComplaintsViewState();
}

class _ComplaintsViewState extends State<ComplaintsView> {
  late String _tab = widget.initialTab;
  String _q = '';
  Key _k = UniqueKey();
  void _reload() => setState(() => _k = UniqueKey());

  Map<String, dynamic> get _query => {
        'q': _q, 'limit': 200,
        ...switch (_tab) {
          'active' => {'status': 'open,in_progress'},
          'overdue' => {'overdue': 'true'},
          'followup' => {'followup_due': 'true'},
          'all' => <String, dynamic>{},
          _ => {'status': _tab},
        },
      };

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppPage(
      title: 'complaints'.tr,
      back: widget.standalone,
      action: RoundButton(icon: Icons.add_rounded, tooltip: 'new_complaint'.tr,
          onTap: () async { if (await Get.to(() => const ComplaintForm()) != null) _reload(); }),
      body: Column(children: [
        SearchBox(hint: 'Search title or ref no.', onChanged: (v) { _q = v; _reload(); }),
        const SizedBox(height: 12),
        PillChips<String>(
          items: [('active', 'pending'.tr), ('followup', 'follow_ups'.tr), ('overdue', 'overdue'.tr), ('resolved', 'resolved'.tr), ('closed', 'closed'.tr), ('all', 'all'.tr)],
          selected: _tab, onSelect: (v) { _tab = v; _reload(); },
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Loader<Map>(
            key: _k,
            load: () async => Map.from(await Api.i.get('/complaints', _query)),
            builder: (c, d, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, navClearance), children: [
              Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 8), child: Text('${fmtNum(d['total'])} ${'complaints'.tr.toLowerCase()}', style: TextStyle(color: p.muted))),
              if ((d['rows'] as List).isEmpty) const Empty(icon: Icons.task_alt_rounded),
              for (final x in d['rows']) ComplaintTile(x, onChanged: reload),
            ]),
          ),
        ),
      ]),
    );
  }
}

class ComplaintTile extends StatelessWidget {
  final Map x;
  final VoidCallback? onChanged;
  const ComplaintTile(this.x, {super.key, this.onChanged});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Glass(
      margin: const EdgeInsets.only(bottom: 10), radius: 22,
      onTap: () async { await Get.to(() => ComplaintDetail(id: x['id'])); onChanged?.call(); },
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(x['ref_no'] ?? '', style: TextStyle(color: p.muted, fontSize: 12)),
          const Spacer(),
          if (x['overdue'] == true) ...[Tag('overdue'.tr, color: p.coral), const SizedBox(width: 6)],
          StatusTag(x['status']),
        ]),
        const SizedBox(height: 6),
        Text(x['title'], style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 15.5)),
        const SizedBox(height: 4),
        Text([x['contact_name'], x['village'], x['assignee']].whereType<String>().join(' · '), style: TextStyle(color: p.muted, fontSize: 12.5)),
        if (x['next_follow_up_at'] != null && (x['status'] == 'open' || x['status'] == 'in_progress')) ...[
          const SizedBox(height: 8),
          Row(children: [Icon(Icons.schedule_rounded, size: 15, color: p.muted), const SizedBox(width: 4),
            Text('${'follow_up'.tr}: ${fmtDateTime(x['next_follow_up_at'])}', style: TextStyle(fontSize: 12.5, color: p.muted))]),
        ],
      ]),
    );
  }
}

class ComplaintDetail extends StatelessWidget {
  final int id;
  const ComplaintDetail({super.key, required this.id});

  Future<void> _followUp(BuildContext context, VoidCallback reload) async {
    final body = TextEditingController();
    DateTime? next;
    final ok = await Get.bottomSheet<bool>(StatefulBuilder(builder: (context, set) => Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('add_follow_up'.tr, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        TextField(controller: body, maxLines: 3, autofocus: true, decoration: InputDecoration(hintText: 'notes'.tr)),
        const SizedBox(height: 10),
        PickerField(label: 'Next follow-up', value: next == null ? null : fmtDateTime(next!.toIso8601String()), icon: Icons.event_outlined,
            onTap: () async { final d = await pickDateTime(context); if (d != null) set(() => next = d); }),
        const SizedBox(height: 16),
        FilledButton(onPressed: () => Get.back(result: true), child: Text('save'.tr)),
      ]),
    )), isScrollControlled: true);
    if (ok == true && body.text.trim().isNotEmpty) {
      await guard(() => Api.i.post('/complaints/$id/updates', {'body': body.text.trim(), 'next_follow_up_at': next?.toUtc().toIso8601String()}));
      reload();
    }
  }

  Future<void> _setStatus(String s, VoidCallback reload) async {
    String? notes;
    if (s == 'resolved') {
      final c = TextEditingController();
      final ok = await Get.dialog<bool>(AlertDialog(title: Text('resolution'.tr), content: TextField(controller: c, maxLines: 3, autofocus: true),
          actions: [TextButton(onPressed: () => Get.back(result: false), child: Text('cancel'.tr)), FilledButton(onPressed: () => Get.back(result: true), child: Text('resolve'.tr))]));
      if (ok != true || c.text.trim().isEmpty) return;
      notes = c.text.trim();
    }
    await guard(() => Api.i.patch('/complaints/$id', {'status': s, 'resolution_notes': ?notes}));
    reload();
  }

  Future<void> _escalate(VoidCallback reload) async {
    final list = await guard(() => Api.i.get('/authorities'));
    if (list == null) return;
    final a = await Get.bottomSheet<Map>(SizedBox(height: 460, child: ListView(children: [
      for (final x in list) ListTile(leading: CircleAvatar(child: Text(x['designation'].toString().substring(0, 2))), title: Text(x['name']),
          subtitle: Text([x['designation'], x['department']].whereType<String>().join(' · ')), onTap: () => Get.back(result: x)),
    ])));
    if (a != null) { await guard(() => Api.i.post('/complaints/$id/escalate', {'authority_id': a['id']})); reload(); }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = Session.to;
    return AppPage(
      title: 'complaints'.tr,
      body: Loader<Map>(
        load: () async => Map.from(await Api.i.get('/complaints/$id')),
        builder: (context, c, reload) {
          final open = c['status'] == 'open' || c['status'] == 'in_progress';
          return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
            Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [Text(c['ref_no'] ?? '', style: TextStyle(color: p.muted)), const Spacer(), StatusTag(c['status'])]),
              const SizedBox(height: 8),
              Text(c['title'], style: Theme.of(context).textTheme.titleLarge),
              if (c['description'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(c['description'])),
              const SizedBox(height: 12),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (c['category'] != null) Tag(c['category'], color: p.sky),
                if (c['department'] != null) Tag(c['department'], outline: true),
                Tag('P${c['priority']}', color: c['priority'] == 1 ? p.coral : p.amber),
                if (c['authority_name'] != null) Tag('↑ ${c['authority_designation']}', color: p.rose),
              ]),
              const Divider(height: 28),
              _kv(context, 'village', c['village']),
              _kv(context, 'contacts', c['contact_name']),
              _kv(context, 'assign_to', c['assignee']),
              _kv(context, 'follow_up', c['next_follow_up_at'] == null ? null : fmtDateTime(c['next_follow_up_at'])),
              if (c['resolution_notes'] != null) _kv(context, 'resolution', c['resolution_notes']),
            ])),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (open) FilledButton.icon(onPressed: () => _followUp(context, reload), icon: const Icon(Icons.add_comment_outlined), label: Text('add_follow_up'.tr)),
              if (c['contact_mobile'] != null)
                OutlinedButton.icon(onPressed: () async { await callContact({'id': c['contact_id'], 'name': c['contact_name'], 'mobile': c['contact_mobile']}, complaintId: id); reload(); },
                    icon: const Icon(Icons.call_outlined), label: Text('call'.tr)),
              if (open) OutlinedButton.icon(onPressed: () => _setStatus('resolved', reload), icon: const Icon(Icons.check_circle_outline), label: Text('resolve'.tr)),
              if (c['status'] == 'resolved' && s.isManager) OutlinedButton(onPressed: () => _setStatus('closed', reload), child: Text('closed'.tr)),
              if (!open) OutlinedButton(onPressed: () => _setStatus('open', reload), child: const Text('Reopen')),
              if (s.isManager && open) OutlinedButton.icon(onPressed: () => _escalate(reload), icon: const Icon(Icons.trending_up_rounded), label: Text('escalate'.tr)),
              if (s.isManager) OutlinedButton.icon(onPressed: () async {
                final u = await pickUser();
                if (u != null) { await guard(() => Api.i.patch('/complaints/$id', {'assigned_to': u['id']})); reload(); }
              }, icon: const Icon(Icons.person_add_alt_outlined), label: Text('assign_to'.tr)),
            ]),
            SectionTitle('history'.tr),
            Glass(child: Column(children: [
              for (final u in (c['updates'] as List).reversed)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Column(children: [
                    Container(width: 12, height: 12, margin: const EdgeInsets.only(top: 4),
                        decoration: BoxDecoration(color: u['kind'] == 'follow_up' ? p.lime : u['kind'] == 'escalate' ? p.rose : p.amber, shape: BoxShape.circle)),
                    Container(width: 2, height: 40, color: p.track),
                  ]),
                  const SizedBox(width: 12),
                  Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(u['kind'] == 'status' && u['to_status'] != null ? '${'status'.tr}: ${(u['to_status'] as String).tr}' : (u['kind'] as String).replaceAll('_', ' ').capitalizeFirst!,
                        style: const TextStyle(fontWeight: FontWeight.w500)),
                    if (u['body'] != null) Text(u['body']),
                    Text('${u['by'] ?? ''} · ${fmtDateTime(u['created_at'])}', style: TextStyle(color: p.muted, fontSize: 12)),
                  ]))),
                ]),
            ])),
          ]);
        },
      ),
    );
  }

  Widget _kv(BuildContext c, String k, String? v) => v == null
      ? const SizedBox.shrink()
      : Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
          SizedBox(width: 120, child: Text(k.tr, style: TextStyle(color: c.pal.muted))), Expanded(child: Text(v)),
        ]));
}

class ComplaintForm extends StatefulWidget {
  final Map? contact;
  const ComplaintForm({super.key, this.contact});
  @override
  State<ComplaintForm> createState() => _ComplaintFormState();
}

class _ComplaintFormState extends State<ComplaintForm> {
  final _title = TextEditingController(), _desc = TextEditingController(), _dept = TextEditingController();
  late Map? _contact = widget.contact;
  Map? _village, _assignee, _authority;
  String? _cat;
  int _prio = 2;
  DateTime? _follow;
  bool _busy = false;
  static const cats = ['Water supply', 'Road', 'Electricity', 'Pension', 'Ration card', 'Police', 'Land record', 'Health', 'Education', 'Other'];

  Future<void> _pickContact() async {
    final ctl = TextEditingController();
    List rows = [];
    final r = await Get.bottomSheet<Map>(StatefulBuilder(builder: (context, set) => SizedBox(
      height: MediaQuery.of(context).size.height * .75,
      child: Column(children: [
        SearchBox(hint: 'search'.tr, controller: ctl, onChanged: (q) async {
          final d = await guard(() => Api.i.get('/contacts', {'q': q, 'limit': 30}));
          if (d != null) set(() => rows = d['rows']);
        }),
        Expanded(child: ListView(children: [
          for (final c in rows) ListTile(leading: Avatar(c['name'], size: 36), title: Text(c['name']), subtitle: Text('${c['village']} · ${c['mobile'] ?? ''}'),
              onTap: () => Get.back(result: c)),
        ])),
      ]),
    )), isScrollControlled: true);
    if (r != null) setState(() => _contact = r);
  }

  Future<void> _save() async {
    if (_title.text.trim().length < 3) { toast('Add a title'); return; }
    if (_contact == null && _village == null) { toast('Choose a contact or a village'); return; }
    setState(() => _busy = true);
    final r = await guard(() => Api.i.post('/complaints', {
          'title': _title.text.trim(), 'description': _desc.text.trim().isEmpty ? null : _desc.text.trim(),
          'contact_id': _contact?['id'], 'village_id': _village?['id'], 'category': _cat,
          'department': _dept.text.trim().isEmpty ? null : _dept.text.trim(), 'priority': _prio,
          'assigned_to': _assignee?['id'], 'authority_id': _authority?['id'], 'next_follow_up_at': _follow?.toUtc().toIso8601String(),
        }));
    if (mounted) setState(() => _busy = false);
    if (r != null) Get.back(result: r);
  }

  @override
  Widget build(BuildContext context) => AppPage(
        title: 'new_complaint'.tr,
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
          PickerField(label: 'contacts'.tr, value: _contact?['name'], icon: Icons.person_search_outlined, onTap: _pickContact),
          const SizedBox(height: 12),
          if (_contact == null) ...[
            PickerField(label: 'village'.tr, value: _village?['name'], onTap: () async { final a = await pickArea(); if (a != null) setState(() => _village = a); }),
            const SizedBox(height: 12),
          ],
          TextField(controller: _title, decoration: InputDecoration(labelText: 'title'.tr)),
          const SizedBox(height: 12),
          TextField(controller: _desc, maxLines: 4, decoration: InputDecoration(labelText: 'description'.tr)),
          const SizedBox(height: 12),
          Text('category'.tr),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final c in cats) ChoiceChip(label: Text(c), selected: _cat == c, onSelected: (_) => setState(() => _cat = c))]),
          const SizedBox(height: 12),
          TextField(controller: _dept, decoration: InputDecoration(labelText: 'department'.tr)),
          const SizedBox(height: 12),
          PickerField(label: 'authority'.tr, value: _authority == null ? null : '${_authority!['designation']} · ${_authority!['name']}', icon: Icons.account_balance_outlined,
              onTap: () async {
                final list = await guard(() => Api.i.get('/authorities'));
                if (list == null) return;
                final a = await Get.bottomSheet<Map>(SizedBox(height: 460, child: ListView(children: [
                  for (final x in list) ListTile(title: Text(x['name']), subtitle: Text([x['designation'], x['department']].whereType<String>().join(' · ')),
                      onTap: () => Get.back(result: x)),
                ])));
                if (a != null) setState(() { _authority = a; if (_dept.text.isEmpty && a['department'] != null) _dept.text = a['department']; });
              }),
          const SizedBox(height: 12),
          SegmentedButton<int>(
            segments: const [ButtonSegment(value: 1, label: Text('High')), ButtonSegment(value: 2, label: Text('Normal')), ButtonSegment(value: 3, label: Text('Low'))],
            selected: {_prio}, onSelectionChanged: (s) => setState(() => _prio = s.first),
          ),
          const SizedBox(height: 12),
          if (Session.to.isManager) ...[
            PickerField(label: 'assign_to'.tr, value: _assignee?['name'], icon: Icons.person_add_alt_outlined,
                onTap: () async { final u = await pickUser(); if (u != null) setState(() => _assignee = u); }),
            const SizedBox(height: 12),
          ],
          PickerField(label: 'follow_up'.tr, value: _follow == null ? null : fmtDateTime(_follow!.toIso8601String()), icon: Icons.event_outlined,
              onTap: () async { final d = await pickDateTime(context); if (d != null) setState(() => _follow = d); }),
          const SizedBox(height: 20),
          FilledButton(onPressed: _busy ? null : _save, child: Text('save'.tr)),
        ]),
      );
}
