import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/session.dart';
import '../core/api.dart';
import '../core/pickers.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'complaints_view.dart';

class TasksView extends StatefulWidget {
  final bool standalone;
  final String initialTab;
  const TasksView({super.key, this.standalone = false, this.initialTab = 'open'});
  @override
  State<TasksView> createState() => _TasksViewState();
}

class _TasksViewState extends State<TasksView> {
  late String _tab = widget.initialTab;
  Key _k = UniqueKey();
  @override
  Widget build(BuildContext context) {
    final s = Session.to;
    final q = switch (_tab) {
      'today' => {'when': 'today'},
      'overdue' => {'when': 'overdue'},
      'done' => {'status': 'done'},
      _ => {'status': 'open'},
    };
    return AppPage(
      title: s.isEmployee ? 'tasks'.tr : 'Tasks',
      back: widget.standalone,
      action: RoundButton(icon: Icons.add_rounded, onTap: () async { if (await Get.to(() => const TaskForm()) != null) setState(() => _k = UniqueKey()); }),
      body: Column(children: [
        PillChips<String>(
          items: [('open', 'pending'.tr), ('today', 'today'.tr), ('overdue', 'overdue'.tr), ('done', 'done'.tr)],
          selected: _tab, onSelect: (v) => setState(() { _tab = v; _k = UniqueKey(); }),
        ),
        const SizedBox(height: 8),
        Expanded(child: Loader<List>(
          key: _k,
          load: () async => await Api.i.get('/tasks', {...q, if (!s.isEmployee) 'mine': 'false', 'limit': 200}),
          builder: (c, rows, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, navClearance), children: [
            if (rows.isEmpty) const Empty(icon: Icons.task_alt_rounded),
            for (final t in rows) TaskTile(t, onChanged: reload),
          ]),
        )),
      ]),
    );
  }
}

class TaskTile extends StatelessWidget {
  final Map t;
  final Future<void> Function()? onChanged;
  const TaskTile(this.t, {super.key, this.onChanged});

  Future<void> _complete() async {
    try {
      await Api.i.patch('/tasks/${t['id']}', {'status': 'done'});
    } on ApiError catch (e) {
      if (e.status != 422) { toast(e.message); return; }
      // Overdue: management asks for the reason.
      final c = TextEditingController();
      final ok = await Get.dialog<bool>(AlertDialog(
        title: Text('delay_reason'.tr),
        content: TextField(controller: c, maxLines: 3, autofocus: true),
        actions: [TextButton(onPressed: () => Get.back(result: false), child: Text('cancel'.tr)), FilledButton(onPressed: () => Get.back(result: true), child: Text('done'.tr))],
      ));
      if (ok != true || c.text.trim().isEmpty) return;
      await guard(() => Api.i.patch('/tasks/${t['id']}', {'status': 'done', 'delay_reason': c.text.trim()}));
    }
    await onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final done = t['status'] == 'done';
    return Glass(
      margin: const EdgeInsets.only(bottom: 10), radius: 22, padding: const EdgeInsets.fromLTRB(8, 10, 14, 10),
      onTap: t['complaint_id'] == null ? null : () async { await Get.to(() => ComplaintDetail(id: t['complaint_id'])); onChanged?.call(); },
      child: Row(children: [
        IconButton(
          onPressed: done ? null : _complete,
          icon: Icon(done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: done ? p.lime : p.muted, size: 28),
        ),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t['title'], style: TextStyle(fontWeight: FontWeight.w500, decoration: done ? TextDecoration.lineThrough : null)),
          const SizedBox(height: 2),
          Text([t['complaint_ref'], t['contact_name'], t['village'], if (!Session.to.isEmployee) t['assignee']].whereType<String>().join(' · '),
              style: TextStyle(color: p.muted, fontSize: 12.5)),
          if (t['delay_reason'] != null) Text('${'delay_reason'.tr}: ${t['delay_reason']}', style: TextStyle(color: p.coral, fontSize: 12)),
          if (t['overdue'] == true && t['delay_reason'] == null)
            Align(alignment: Alignment.centerLeft, child: TextButton.icon(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact, foregroundColor: p.coral),
              icon: const Icon(Icons.help_outline_rounded, size: 16),
              label: Text(Session.to.id == t['assigned_to'] ? 'give_reason'.tr : 'ask_reason'.tr),
              onPressed: () async {
                if (Session.to.id != t['assigned_to']) {
                  if (await guard(() => Api.i.post('/tasks/${t['id']}/ask-reason')) != null) toast('${t['assignee']} ✓');
                  return;
                }
                final c = TextEditingController();
                final ok = await Get.dialog<bool>(AlertDialog(title: Text('delay_reason'.tr), content: TextField(controller: c, maxLines: 3, autofocus: true),
                    actions: [TextButton(onPressed: () => Get.back(result: false), child: Text('cancel'.tr)), FilledButton(onPressed: () => Get.back(result: true), child: Text('save'.tr))]));
                if (ok == true && c.text.trim().length > 1) { await guard(() => Api.i.post('/tasks/${t['id']}/reason', {'reason': c.text.trim()})); await onChanged?.call(); }
              },
            )),
        ])),
        if (t['due_at'] != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: t['overdue'] == true ? p.coral : p.ink, borderRadius: BorderRadius.circular(30)),
            child: Text(fmtTime(t['due_at']).isEmpty ? '' : '${DateTime.parse(t['due_at']).toLocal().day}/${DateTime.parse(t['due_at']).toLocal().month} ${fmtTime(t['due_at'])}',
                style: TextStyle(color: t['overdue'] == true ? Colors.white : p.onInk, fontSize: 12)),
          ),
      ]),
    );
  }
}

class TaskForm extends StatefulWidget {
  const TaskForm({super.key});
  @override
  State<TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<TaskForm> {
  final _title = TextEditingController(), _desc = TextEditingController();
  Map? _user;
  DateTime? _due;
  @override
  Widget build(BuildContext context) {
    final s = Session.to;
    return AppPage(
      title: 'Task',
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
        TextField(controller: _title, decoration: InputDecoration(labelText: 'title'.tr)),
        const SizedBox(height: 12),
        TextField(controller: _desc, maxLines: 3, decoration: InputDecoration(labelText: 'description'.tr)),
        const SizedBox(height: 12),
        if (s.isManager) ...[
          PickerField(label: 'assign_to'.tr, value: _user?['name'], onTap: () async { final u = await pickUser(); if (u != null) setState(() => _user = u); }),
          const SizedBox(height: 12),
        ],
        PickerField(label: 'Due', value: _due == null ? null : fmtDateTime(_due!.toIso8601String()), icon: Icons.event_outlined,
            onTap: () async { final d = await pickDateTime(context); if (d != null) setState(() => _due = d); }),
        const SizedBox(height: 20),
        FilledButton(onPressed: () async {
          final r = await guard(() => Api.i.post('/tasks', {
                'title': _title.text.trim(), 'description': _desc.text.trim().isEmpty ? null : _desc.text.trim(),
                'assigned_to': _user?['id'] ?? s.id, 'due_at': _due?.toUtc().toIso8601String(),
              }));
          if (r != null) Get.back(result: r);
        }, child: Text('save'.tr)),
      ]),
    );
  }
}
