import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import '../controllers/session.dart';
import '../core/api.dart';
import '../core/pickers.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

/// Month calendar of meetings & events (the "Calendar" screen of the reference).
class CalendarView extends StatefulWidget {
  const CalendarView({super.key});
  @override
  State<CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends State<CalendarView> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _day = DateUtils.dateOnly(DateTime.now());
  List _events = [];
  bool _loading = true;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    final from = DateTime(_month.year, _month.month).toUtc().toIso8601String();
    final to = DateTime(_month.year, _month.month + 1).toUtc().toIso8601String();
    final r = await guard(() => Api.i.get('/events', {'from': from, 'to': to, 'limit': 500}));
    if (mounted) setState(() { _events = r ?? []; _loading = false; });
  }

  List _on(DateTime d) => _events.where((e) => DateUtils.isSameDay(DateTime.parse(e['starts_at']).toLocal(), d)).toList();

  void _shift(int m) { _month = DateTime(_month.year, _month.month + m); _load(); }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final first = DateTime(_month.year, _month.month);
    final lead = first.weekday - 1; // Monday first
    final days = DateUtils.getDaysInMonth(_month.year, _month.month);
    final today = _on(_day);
    return AppPage(
      title: 'calendar'.tr,
      back: false,
      action: Session.to.isManager
          ? RoundButton(icon: Icons.add_rounded, tooltip: 'new_event'.tr, onTap: () async { if (await Get.to(() => EventForm(day: _day)) != null) _load(); })
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, navClearance), children: [
          Glass(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
            child: Column(children: [
              Row(children: [
                RoundButton(icon: Icons.chevron_left_rounded, onTap: () => _shift(-1)),
                Expanded(child: Text(DateFormat('MMMM yyyy').format(_month), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge)),
                RoundButton(icon: Icons.chevron_right_rounded, onTap: () => _shift(1)),
              ]),
              const SizedBox(height: 14),
              Row(children: [for (final d in ['M', 'T', 'W', 'T', 'F', 'S', 'S']) Expanded(child: Center(child: Text(d, style: const TextStyle(fontWeight: FontWeight.w500))))]),
              const SizedBox(height: 8),
              if (_loading) const LinearProgressIndicator(minHeight: 2),
              GridView.count(
                crossAxisCount: 7, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 6, crossAxisSpacing: 6,
                children: [
                  for (var i = 0; i < lead; i++) const SizedBox.shrink(),
                  for (var d = 1; d <= days; d++) _dayCell(context, DateTime(_month.year, _month.month, d)),
                ],
              ),
            ]),
          ),
          SectionTitle(DateUtils.isSameDay(_day, DateTime.now()) ? 'today'.tr : DateFormat('d MMMM').format(_day),
              trailing: Text('${today.length} ${'events'.tr.toLowerCase()}', style: TextStyle(color: p.muted))),
          if (today.isEmpty) const Glass(child: Empty(icon: Icons.event_busy_outlined)),
          for (final e in today) EventTile(e, onChanged: _load),
        ]),
      ),
    );
  }

  Widget _dayCell(BuildContext context, DateTime d) {
    final p = context.pal;
    final has = _on(d).isNotEmpty;
    final sel = DateUtils.isSameDay(d, _day);
    final isToday = DateUtils.isSameDay(d, DateTime.now());
    return GestureDetector(
      onTap: () => setState(() => _day = d),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: sel ? p.lime : has ? p.ink : p.glass,
          border: Border.all(color: isToday && !sel ? p.lime : p.glassBorder, width: isToday && !sel ? 2 : 1),
        ),
        child: Text('${d.day}', style: TextStyle(fontSize: 13, color: sel ? const Color(0xFF1A1D16) : has ? p.onInk : p.text, fontWeight: sel || has ? FontWeight.w600 : null)),
      ),
    );
  }
}

class EventTile extends StatelessWidget {
  final Map e;
  final VoidCallback? onChanged;
  const EventTile(this.e, {super.key, this.onChanged});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Glass(
      margin: const EdgeInsets.only(bottom: 10), radius: 30, padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      onTap: () async { await Get.to(() => EventDetail(id: e['id'])); onChanged?.call(); },
      child: Row(children: [
        Container(width: 46, height: 46, decoration: BoxDecoration(color: e['kind'] == 'event' ? p.amber : p.sky, shape: BoxShape.circle),
            child: Icon(e['kind'] == 'event' ? Icons.celebration_outlined : Icons.groups_outlined, color: const Color(0xFF1A1D16))),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e['title'], style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
          Text([e['village'], e['location']].whereType<String>().join(' · '), style: TextStyle(color: p.muted, fontSize: 12.5), overflow: TextOverflow.ellipsis),
        ])),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: p.ink, borderRadius: BorderRadius.circular(30)),
          child: Text(fmtTime(e['starts_at']), style: TextStyle(color: p.onInk, fontSize: 12.5)),
        ),
      ]),
    );
  }
}

class EventDetail extends StatelessWidget {
  final int id;
  const EventDetail({super.key, required this.id});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppPage(
      title: 'events'.tr,
      body: Loader<Map>(
        load: () async => Map.from(await Api.i.get('/events/$id')),
        builder: (context, e, reload) {
          final ps = e['participants'] as List;
          final attended = ps.where((x) => x['attended'] == true).length;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
            Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Tag((e['kind'] as String).capitalizeFirst!, color: e['kind'] == 'event' ? p.amber : p.sky),
              const SizedBox(height: 8),
              Text(e['title'], style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text('${fmtDateTime(e['starts_at'])}${e['location'] != null ? ' · ${e['location']}' : ''}', style: TextStyle(color: p.muted)),
              if (e['description'] != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(e['description'])),
              if (e['minutes'] != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text('Minutes: ${e['minutes']}')),
              const SizedBox(height: 14),
              SegmentBar(ratio: ps.isEmpty ? 0 : attended / ps.length, color: p.lime, label: '$attended/${ps.length} ${'attended'.tr}'),
            ])),
            if (Session.to.isManager && e['village_id'] != null)
              Padding(padding: const EdgeInsets.only(top: 12), child: OutlinedButton.icon(
                icon: const Icon(Icons.group_add_outlined), label: const Text('Invite everyone in the village'),
                onPressed: () async {
                  final r = await guard(() => Api.i.post('/events/$id/participants', {'village_id': e['village_id']}));
                  if (r != null) { toast('Invited ${r['added']}'); reload(); }
                },
              )),
            if (Session.to.isManager && ps.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 8), child: OutlinedButton.icon(
                icon: const Icon(Icons.campaign_outlined), label: Text('send_notice'.tr),
                onPressed: () async {
                  final r = await guard(() => Api.i.post('/events/$id/notify'));
                  if (r == null) return;
                  toast(r['whatsapp_configured'] == true ? '${r['sent']}/${r['recipients']} sent' : 'WhatsApp is not set up on the server yet');
                },
              )),
            SectionTitle('${'invited'.tr} (${ps.length})'),
            Glass(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), child: Column(children: [
              if (ps.isEmpty) const Empty(),
              for (final x in ps)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero, value: x['attended'] == true, title: Text(x['name']),
                  subtitle: Text([x['village'], x['mobile']].whereType<String>().join(' · ')),
                  onChanged: (v) async { await guard(() => Api.i.put('/events/$id/attendance', {'contact_id': x['id'], 'attended': v})); reload(); },
                ),
            ])),
          ]);
        },
      ),
    );
  }
}

class EventForm extends StatefulWidget {
  final DateTime? day;
  final Map? village;
  const EventForm({super.key, this.day, this.village});
  @override
  State<EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<EventForm> {
  final _title = TextEditingController(), _loc = TextEditingController(), _desc = TextEditingController();
  late Map? _village = widget.village;
  late DateTime _at = (widget.day ?? DateTime.now()).copyWith(hour: 11, minute: 0);
  String _kind = 'meeting';
  @override
  Widget build(BuildContext context) => AppPage(
        title: 'new_event'.tr,
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
          SegmentedButton<String>(segments: const [ButtonSegment(value: 'meeting', label: Text('Meeting')), ButtonSegment(value: 'event', label: Text('Event'))],
              selected: {_kind}, onSelectionChanged: (s) => setState(() => _kind = s.first)),
          const SizedBox(height: 12),
          TextField(controller: _title, decoration: InputDecoration(labelText: 'title'.tr)),
          const SizedBox(height: 12),
          PickerField(label: 'village'.tr, value: _village?['name'], onTap: () async { final a = await pickArea(); if (a != null) setState(() => _village = a); }),
          const SizedBox(height: 12),
          PickerField(label: 'Date & time', value: fmtDateTime(_at.toIso8601String()), icon: Icons.event_outlined,
              onTap: () async { final d = await pickDateTime(context, initial: _at); if (d != null) setState(() => _at = d); }),
          const SizedBox(height: 12),
          TextField(controller: _loc, decoration: const InputDecoration(labelText: 'Location')),
          const SizedBox(height: 12),
          TextField(controller: _desc, maxLines: 3, decoration: InputDecoration(labelText: 'description'.tr)),
          const SizedBox(height: 20),
          FilledButton(onPressed: () async {
            final r = await guard(() => Api.i.post('/events', {
                  'kind': _kind, 'title': _title.text.trim(), 'village_id': _village?['id'], 'starts_at': _at.toUtc().toIso8601String(),
                  'location': _loc.text.trim().isEmpty ? null : _loc.text.trim(), 'description': _desc.text.trim().isEmpty ? null : _desc.text.trim(),
                }));
            if (r != null) Get.back(result: r);
          }, child: Text('save'.tr)),
        ]),
      );
}
