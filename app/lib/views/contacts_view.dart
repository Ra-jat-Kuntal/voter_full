import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';
import '../controllers/session.dart';
import '../core/api.dart';
import '../core/file_helper.dart';
import '../core/pickers.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'complaints_view.dart';

/// Contact list with search, quick chips, advanced filters, saved lists, import and export.
class ContactsView extends StatefulWidget {
  final bool standalone;
  final Map<String, dynamic>? preset;
  const ContactsView({super.key, this.standalone = false, this.preset});
  @override
  State<ContactsView> createState() => _ContactsViewState();
}

class _ContactsViewState extends State<ContactsView> {
  final _rows = <Map>[];
  final _scroll = ScrollController();
  late Map<String, dynamic> _f = {...?widget.preset};
  String _chip = 'all';
  int _total = 0;
  bool _loading = false, _done = false;
  String? _error;
  Timer? _deb;

  static const _chips = {
    'all': <String, dynamic>{},
    'male': {'gender': 'M'},
    'female': {'gender': 'F'},
    '18-25': {'age_min': 18, 'age_max': 25},
    '26-40': {'age_min': 26, 'age_max': 40},
    '41-60': {'age_min': 41, 'age_max': 60},
    '60+': {'age_min': 61},
    'birthdays': {'birthday': 'week'},
    'anniversaries': {'anniversary': 'week'},
  };

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() { if (_scroll.position.extentAfter < 400) _more(); });
    _reload();
  }

  Map<String, dynamic> get _query => {..._f, ...?_chips[_chip]};

  Future<void> _reload() async {
    setState(() { _rows.clear(); _done = false; _error = null; });
    await _more();
  }

  Future<void> _more() async {
    if (_loading || _done) return;
    setState(() => _loading = true);
    try {
      final r = await Api.i.get('/contacts', {..._query, 'limit': 50, 'offset': _rows.length});
      setState(() {
        _total = r['total'];
        _rows.addAll(List<Map>.from(r['rows']));
        _done = _rows.length >= _total;
      });
    } on ApiError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _search(String q) {
    _deb?.cancel();
    _deb = Timer(const Duration(milliseconds: 350), () { _f['q'] = q; _reload(); });
  }

  Future<void> _openFilters() async {
    final r = await showSheet<Map<String, dynamic>>(FilterSheet(initial: _f));
    if (r != null) { _f = r; _reload(); }
  }

  Future<void> _menu(String v) async {
    if (v == 'lists') {
      final lists = await guard(() => Api.i.get('/filters'));
      if (lists == null) return;
      final pick = await showSheet<Map>(SizedBox(height: 380, child: ListView(children: [
        if (lists.isEmpty) const Empty(),
        for (final l in lists) ListTile(leading: const Icon(Icons.bookmark_outline_rounded), title: Text(l['name']),
            subtitle: l['shared'] == true ? Text(l['owner']) : null, onTap: () => Get.back(result: l)),
      ])));
      if (pick != null) { _f = Map<String, dynamic>.from(pick['filter']); _chip = 'all'; _reload(); }
    } else if (v == 'save') {
      final c = TextEditingController();
      final ok = await Get.dialog<bool>(AlertDialog(title: Text('save_list'.tr), content: TextField(controller: c, autofocus: true),
          actions: [TextButton(onPressed: () => Get.back(result: false), child: Text('cancel'.tr)), FilledButton(onPressed: () => Get.back(result: true), child: Text('save'.tr))]));
      if (ok == true && c.text.trim().isNotEmpty) {
        final f = Map<String, dynamic>.from(_query)..removeWhere((k, v) => v == null || v == '');
        for (final k in ['gender', 'status']) { if (f[k] is String) f[k] = [f[k]]; }
        if (await guard(() => Api.i.post('/filters', {'name': c.text.trim(), 'filter': f, 'shared': Session.to.isManager})) != null) toast('Saved');
      }
    } else if (v == 'export') {
      final bytes = await guard(() => Api.i.download('/contacts/export', _query));
      if (bytes == null) return;
      if (await FilePickerHelper.save('contacts.csv', bytes, 'text/csv')) toast('Exported ${fmtNum(_total)}');
    } else if (v == 'import') {
      final file = await FilePickerHelper.pick(['csv', 'xlsx']);
      if (file == null) return;
      final village = await pickArea(title: 'Village for rows with no address (optional)');
      toast('Importing…');
      final r = await guard(() => Api.i.upload('/contacts/import', file.$1, file.$2, fields: {if (village != null) 'village_id': '${village['id']}'}));
      if (r != null) {
        await Get.dialog(AlertDialog(
          title: Text('import'.tr),
          content: SingleChildScrollView(child: Text('Added ${r['inserted']}, updated ${r['updated']}, errors ${(r['errors'] as List).length}'
              '${(r['areas_created'] ?? 0) > 0 ? '\nNew tehsils/villages created: ${r['areas_created']}' : ''}\n\n'
              '${(r['errors'] as List).take(30).map((e) => 'Row ${e['row']}: ${e['message']}').join('\n')}')),
          actions: [FilledButton(onPressed: Get.back, child: const Text('OK'))],
        ));
        _reload();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = Session.to;
    final activeFilters = _f.entries.where((e) => e.key != 'q' && !e.key.startsWith('_') && e.key != 'area_id' && e.value != null && e.value != '').length
        + (_f['area_ids'] == null && _f['area_id'] != null ? 1 : 0);
    return AppPage(
      title: 'contacts'.tr,
      back: widget.standalone,
      action: PopupMenuButton<String>(
        onSelected: _menu,
        icon: const Icon(Icons.more_horiz_rounded),
        itemBuilder: (_) => [
          PopupMenuItem(value: 'lists', child: Text('saved_lists'.tr)),
          PopupMenuItem(value: 'save', child: Text('save_list'.tr)),
          if (s.canExport) PopupMenuItem(value: 'export', child: Text('export'.tr)),
          if (s.isManager) PopupMenuItem(value: 'import', child: Text('import'.tr)),
        ],
      ),
      fab: Padding(
        padding: const EdgeInsets.only(bottom: 84),
        child: FloatingActionButton(
          backgroundColor: p.ink, foregroundColor: p.onInk, shape: const CircleBorder(), tooltip: 'add_contact'.tr,
          onPressed: () async { if (await Get.to(() => const ContactForm()) != null) _reload(); },
          child: const Icon(Icons.add_rounded),
        ),
      ),
      body: Column(children: [
        SearchBox(hint: 'search'.tr, onChanged: _search, trailing: IconButton(
          icon: Badge(isLabelVisible: activeFilters > 0, label: Text('$activeFilters'), backgroundColor: p.coral, child: const Icon(Icons.tune_rounded)),
          onPressed: _openFilters, tooltip: 'filters'.tr,
        )),
        const SizedBox(height: 12),
        PillChips<String>(
          items: [for (final k in _chips.keys) (k, k == 'all' ? 'all'.tr : k == 'male' ? 'male'.tr : k == 'female' ? 'female'.tr : k == 'birthdays' ? 'birthdays'.tr : k == 'anniversaries' ? 'anniversaries'.tr : k)],
          selected: _chip, onSelect: (v) { setState(() => _chip = v); _reload(); },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
          child: Row(children: [
            Text('${fmtNum(_total)} ${'contacts'.tr.toLowerCase()}', style: TextStyle(color: p.muted)),
            const Spacer(),
            if (activeFilters > 0) TextButton(onPressed: () { _f = {'q': _f['q']}; _reload(); }, child: Text('clear'.tr)),
          ]),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _reload,
            child: _error != null && _rows.isEmpty
                ? ListView(children: [Empty(text: _error, icon: Icons.cloud_off_rounded), Center(child: OutlinedButton(onPressed: _reload, child: Text('retry'.tr)))])
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, navClearance + 40),
                    itemCount: _rows.length + 1,
                    itemBuilder: (_, i) {
                      if (i == _rows.length) {
                        return _loading ? const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
                            : _rows.isEmpty ? const Empty(icon: Icons.person_search_outlined) : const SizedBox.shrink();
                      }
                      return ContactTile(_rows[i], onChanged: _reload);
                    },
                  ),
          ),
        ),
      ]),
    );
  }
}

class ContactTile extends StatelessWidget {
  final Map c;
  final VoidCallback? onChanged;
  const ContactTile(this.c, {super.key, this.onChanged});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final sub = [
      if (c['age'] != null) '${c['age']}${c['gender'] ?? ''}',
      [c['village'], c['tehsil']].whereType<String>().join(', '),
      if (c['voter_list_no'] != null) c['voter_list_no'],
    ].join(' · ');
    return Glass(
      margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.fromLTRB(12, 10, 8, 10), radius: 22,
      onTap: () async { final r = await Get.to(() => ContactDetail(id: c['id'])); if (r == true) onChanged?.call(); },
      child: Row(children: [
        Avatar(c['name'], ring: c['status'] == 'active' ? null : statusColor(context, c['status'])),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(c['name'], style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
          const SizedBox(height: 2),
          Text(sub, style: TextStyle(color: p.muted, fontSize: 12.5), overflow: TextOverflow.ellipsis),
        ])),
        if (c['mobile'] != null)
          IconButton(icon: const Icon(Icons.call_outlined), tooltip: 'call'.tr, onPressed: () => callContact(c)),
      ]),
    );
  }
}

/// Opens the dialer, then asks how the call went and logs it (call history + optional follow-up task).
Future<void> callContact(Map c, {int? complaintId}) async {
  final started = DateTime.now();
  await launchUrl(Uri(scheme: 'tel', path: c['mobile']));
  await Future.delayed(const Duration(seconds: 1));
  await showSheet(_CallLog(contact: c, started: started, complaintId: complaintId));
}

class _CallLog extends StatefulWidget {
  final Map contact;
  final DateTime started;
  final int? complaintId;
  const _CallLog({required this.contact, required this.started, this.complaintId});
  @override
  State<_CallLog> createState() => _CallLogState();
}

class _CallLogState extends State<_CallLog> {
  String _outcome = 'connected';
  final _min = TextEditingController(text: '1');
  final _notes = TextEditingController();
  DateTime? _follow;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${'log_call'.tr} · ${widget.contact['name']}', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final o in ['connected', 'no_answer', 'busy', 'switched_off', 'wrong_number', 'callback'])
              ChoiceChip(label: Text(o.replaceAll('_', ' ')), selected: _outcome == o, onSelected: (_) => setState(() => _outcome = o)),
          ]),
          const SizedBox(height: 12),
          TextField(controller: _min, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'duration'.tr)),
          const SizedBox(height: 10),
          TextField(controller: _notes, decoration: InputDecoration(labelText: 'notes'.tr)),
          const SizedBox(height: 10),
          PickerField(label: 'follow_up'.tr, value: _follow == null ? null : fmtDateTime(_follow!.toIso8601String()), icon: Icons.event_outlined,
              onTap: () async { final d = await pickDateTime(context); if (d != null) setState(() => _follow = d); }),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () async {
              final r = await guard(() => Api.i.post('/calls', {
                    'contact_id': widget.contact['id'], 'complaint_id': widget.complaintId, 'outcome': _outcome,
                    'started_at': widget.started.toUtc().toIso8601String(),
                    'duration_sec': ((double.tryParse(_min.text) ?? 0) * 60).round(),
                    'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
                    'follow_up_at': _follow?.toUtc().toIso8601String(),
                  }));
              if (r != null) Get.back();
            },
            child: Text('save'.tr),
          ),
        ])),
      );
}

class FilterSheet extends StatefulWidget {
  final Map<String, dynamic> initial;
  const FilterSheet({super.key, required this.initial});
  @override
  State<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<FilterSheet> {
  late final Map<String, dynamic> f = {...widget.initial};
  List<Map> _areas = [];
  final _ageMin = TextEditingController(), _ageMax = TextEditingController(), _booth = TextEditingController();

  @override
  void initState() {
    super.initState();
    _ageMin.text = '${f['age_min'] ?? ''}';
    _ageMax.text = '${f['age_max'] ?? ''}';
    _booth.text = '${f['booth_no'] ?? ''}';
    // Older saved lists hold a single area_id; treat it as a one-area list.
    if (f['area_id'] != null && f['area_ids'] == null) {
      f['area_ids'] = [f['area_id']];
      if (f['_area_name'] != null) f['_areas'] = [{'id': f['area_id'], 'name': f['_area_name']}];
    }
    f.remove('area_id'); f.remove('_area_name');
    _areas = [for (final a in (f['_areas'] as List? ?? [])) Map.from(a)];
  }

  String? _areaLabel() {
    if (_areas.isNotEmpty) return _areas.map((a) => a['name']).join(', ');
    final n = (f['area_ids'] as List?)?.length ?? 0;
    return n == 0 ? null : '$n ${'areas'.tr}';
  }

  Widget _seg(String key, List<(String?, String)> opts) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (v, l) in opts) ChoiceChip(label: Text(l), selected: f[key] == v, onSelected: (_) => setState(() => f[key] = v)),
        ]),
      );

  @override
  Widget build(BuildContext context) => SizedBox(
        height: MediaQuery.of(context).size.height * .82,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: [
          Text('filters'.tr, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          PickerField(label: 'area'.tr, value: _areaLabel(), onTap: () async {
            final r = await pickAreas(initial: _areas, title: 'area'.tr);
            if (r == null) return;
            setState(() {
              _areas = r;
              f['area_ids'] = r.isEmpty ? null : [for (final a in r) a['id']];
              f['_areas'] = r.isEmpty ? null : r;
            });
          }),
          const SizedBox(height: 14),
          Text('gender'.tr), const SizedBox(height: 6),
          _seg('gender', [(null, 'all'.tr), ('M', 'male'.tr), ('F', 'female'.tr), ('O', 'other'.tr)]),
          Text('age'.tr), const SizedBox(height: 6),
          Row(children: [
            Expanded(child: TextField(controller: _ageMin, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: 'Min'))),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: _ageMax, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: 'Max'))),
          ]),
          const SizedBox(height: 14),
          Text('status'.tr), const SizedBox(height: 6),
          _seg('status', [(null, 'all'.tr), ('active', 'active'.tr), ('shifted', 'shifted'.tr), ('deceased', 'deceased'.tr)]),
          Text('birthdays'.tr), const SizedBox(height: 6),
          _seg('birthday', [(null, 'all'.tr), ('today', 'today'.tr), ('week', '7 days'), ('month', '31 days')]),
          Text('anniversaries'.tr), const SizedBox(height: 6),
          _seg('anniversary', [(null, 'all'.tr), ('today', 'today'.tr), ('week', '7 days'), ('month', '31 days')]),
          TextField(controller: _booth, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'booth'.tr)),
          const SizedBox(height: 8),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Has mobile number'), value: f['has_mobile'] == true,
              onChanged: (v) => setState(() => f['has_mobile'] = v ? true : null)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Has open complaint'), value: f['has_open_complaint'] == true,
              onChanged: (v) => setState(() => f['has_open_complaint'] = v ? true : null)),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => Get.back(result: <String, dynamic>{'q': f['q']}), child: Text('clear'.tr))),
            const SizedBox(width: 12),
            Expanded(child: FilledButton(onPressed: () {
              f['age_min'] = int.tryParse(_ageMin.text);
              f['age_max'] = int.tryParse(_ageMax.text);
              f['booth_no'] = int.tryParse(_booth.text);
              Get.back(result: f);
            }, child: Text('apply'.tr))),
          ]),
        ]),
      );
}

// ---------------------------------------------------------------- detail
class ContactDetail extends StatelessWidget {
  final int id;
  const ContactDetail({super.key, required this.id});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppPage(
      title: 'contacts'.tr,
      body: Loader<Map>(
        load: () async => Map.from(await Api.i.get('/contacts/$id')),
        builder: (context, c, reload) {
          final crumbs = (c['breadcrumb'] as List).map((b) => b['name']).join(' / ');
          Widget row(String k, String? v) => v == null || v.isEmpty
              ? const SizedBox.shrink()
              : Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Row(children: [
                  SizedBox(width: 130, child: Text(k.tr, style: TextStyle(color: p.muted))),
                  Expanded(child: Text(v)),
                ]));
          return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
            Glass(child: Column(children: [
              Avatar(c['name'], size: 76),
              const SizedBox(height: 12),
              Text(c['name'], style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
              if (c['father_name'] != null) Text('S/o, D/o ${c['father_name']}', style: TextStyle(color: p.muted)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
                StatusTag(c['status']),
                if (c['age'] != null) Tag('${c['age']} yrs', outline: true),
                for (final t in c['tags'] ?? []) Tag(t, color: p.sky),
              ]),
              const SizedBox(height: 16),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (c['mobile'] != null) ...[
                  RoundButton(icon: Icons.call_outlined, filled: true, tooltip: 'call'.tr, onTap: () async { await callContact(c); reload(); }),
                  const SizedBox(width: 12),
                  RoundButton(icon: Icons.chat_outlined, tooltip: 'whatsapp'.tr,
                      onTap: () => launchUrl(Uri.parse('https://wa.me/91${c['mobile']}'), mode: LaunchMode.externalApplication)),
                  const SizedBox(width: 12),
                ],
                RoundButton(icon: Icons.report_gmailerrorred_outlined, tooltip: 'new_complaint'.tr,
                    onTap: () async { if (await Get.to(() => ComplaintForm(contact: c)) != null) reload(); }),
                const SizedBox(width: 12),
                RoundButton(icon: Icons.edit_outlined, tooltip: 'edit'.tr,
                    onTap: () async { if (await Get.to(() => ContactForm(existing: c)) != null) reload(); }),
                if (Session.to.isManager) ...[
                  const SizedBox(width: 12),
                  RoundButton(icon: Icons.delete_outline_rounded, tooltip: 'delete'.tr, onTap: () async {
                    final ok = await Get.dialog<bool>(AlertDialog(title: Text('${'delete'.tr} ${c['name']}?'), actions: [
                      TextButton(onPressed: () => Get.back(result: false), child: Text('cancel'.tr)),
                      FilledButton(onPressed: () => Get.back(result: true), child: Text('delete'.tr)),
                    ]));
                    if (ok == true && await guard(() => Api.i.delete('/contacts/$id')) != null) Get.back(result: true);
                  }),
                ],
              ]),
            ])),
            const SizedBox(height: 12),
            Glass(child: Column(children: [
              row('mobile', c['mobile']), row('village', crumbs), row('address', c['address']),
              row('dob', c['dob'] == null ? null : fmtDate(c['dob'])), row('anniversary', c['anniversary'] == null ? null : fmtDate(c['anniversary'])),
              row('gender', {'M': 'male'.tr, 'F': 'female'.tr, 'O': 'other'.tr}[c['gender']]),
              row('booth', c['booth_no']?.toString()), row('voter_no', c['voter_list_no']), row('notes', c['notes']),
            ])),
            SectionTitle('complaints'.tr),
            if ((c['complaints'] as List).isEmpty) const Glass(child: Empty()),
            for (final x in c['complaints']) ComplaintTile({...x, 'contact_name': c['name'], 'village': c['village']}, onChanged: reload),
            SectionTitle('history'.tr),
            Glass(child: Column(children: [
              if ((c['calls'] as List).isEmpty && (c['events'] as List).isEmpty) const Empty(),
              for (final x in c['calls'])
                ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.call_made_rounded),
                    title: Text('${(x['outcome'] as String).replaceAll('_', ' ')} · ${(x['duration_sec'] / 60).toStringAsFixed(1)} min'),
                    subtitle: Text([x['by'], x['notes']].whereType<String>().join(' · ')),
                    trailing: Text(ago(x['started_at']), style: TextStyle(color: p.muted))),
              for (final x in c['events'])
                ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.event_available_outlined), title: Text(x['title']),
                    subtitle: Text(x['attended'] == true ? 'attended'.tr : 'invited'.tr), trailing: Text(fmtDate(x['starts_at']), style: TextStyle(color: p.muted))),
            ])),
          ]);
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- form
class ContactForm extends StatefulWidget {
  final Map? existing;
  final Map? village;
  const ContactForm({super.key, this.existing, this.village});
  @override
  State<ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<ContactForm> {
  final _form = GlobalKey<FormState>();
  late final Map<String, dynamic> v = {
    'gender': 'M', 'status': 'active',
    if (widget.village != null) ...{'village_id': widget.village!['id'], 'village': widget.village!['name']},
    ...?widget.existing?.cast<String, dynamic>(),
  };
  final _c = <String, TextEditingController>{};
  bool _busy = false;

  TextEditingController _ctl(String k) => _c.putIfAbsent(k, () => TextEditingController(text: v[k]?.toString() ?? ''));

  Widget _text(String k, String label, {TextInputType? type, String? Function(String?)? validator, int lines = 1}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(controller: _ctl(k), keyboardType: type, validator: validator, maxLines: lines,
            decoration: InputDecoration(labelText: label.tr)),
      );

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (v['village_id'] == null) { toast('Choose a village'); return; }
    String? t(String k) => _ctl(k).text.trim().isEmpty ? null : _ctl(k).text.trim();
    final body = {
      'village_id': v['village_id'], 'name': t('name'), 'father_name': t('father_name'), 'gender': v['gender'],
      'mobile': t('mobile'), 'address': t('address'), 'voter_list_no': t('voter_list_no'), 'status': v['status'],
      'booth_no': int.tryParse(_ctl('booth_no').text), 'dob': v['dob'], 'anniversary': v['anniversary'], 'notes': t('notes'),
      if (v['dob'] == null && int.tryParse(_ctl('age').text) != null) 'age_years': int.parse(_ctl('age').text),
    };
    setState(() => _busy = true);
    final r = await guard(() => widget.existing == null ? Api.i.post('/contacts', body) : Api.i.patch('/contacts/${widget.existing!['id']}', body));
    if (mounted) setState(() => _busy = false);
    if (r != null) Get.back(result: r);
  }

  @override
  Widget build(BuildContext context) => AppPage(
        title: widget.existing == null ? 'add_contact'.tr : 'edit'.tr,
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
            PickerField(label: 'village'.tr, value: v['village'], onTap: () async {
              final a = await pickArea();
              if (a != null) setState(() { v['village_id'] = a['id']; v['village'] = a['name']; });
            }),
            const SizedBox(height: 12),
            _text('name', 'name', validator: (s) => (s ?? '').trim().length < 2 ? 'Required' : null),
            _text('father_name', 'father'),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SegmentedButton<String>(
                segments: [ButtonSegment(value: 'M', label: Text('male'.tr)), ButtonSegment(value: 'F', label: Text('female'.tr)), ButtonSegment(value: 'O', label: Text('other'.tr))],
                selected: {v['gender'] ?? 'M'}, onSelectionChanged: (s) => setState(() => v['gender'] = s.first),
              ),
            ),
            _text('mobile', 'mobile', type: TextInputType.phone,
                validator: (s) => (s ?? '').isEmpty || RegExp(r'^[6-9]\d{9}$').hasMatch(s!) ? null : '10-digit mobile'),
            Row(children: [
              Expanded(child: PickerField(label: 'dob'.tr, value: v['dob'] == null ? null : fmtDate(v['dob']), icon: Icons.cake_outlined, onTap: () async {
                final d = await pickDate(context, initial: DateTime.tryParse(v['dob'] ?? '') ?? DateTime(1985), last: DateTime.now());
                if (d != null) setState(() => v['dob'] = d.toIso8601String().substring(0, 10));
              })),
              const SizedBox(width: 10),
              SizedBox(width: 100, child: Padding(padding: const EdgeInsets.only(top: 12), child: _text('age', 'age', type: TextInputType.number))),
            ]),
            const SizedBox(height: 12),
            PickerField(label: 'anniversary'.tr, value: v['anniversary'] == null ? null : fmtDate(v['anniversary']), icon: Icons.favorite_border, onTap: () async {
              final d = await pickDate(context, initial: DateTime.tryParse(v['anniversary'] ?? ''), last: DateTime.now());
              if (d != null) setState(() => v['anniversary'] = d.toIso8601String().substring(0, 10));
            }),
            const SizedBox(height: 12),
            _text('address', 'address', lines: 2),
            Row(children: [
              Expanded(child: _text('booth_no', 'booth', type: TextInputType.number)),
              const SizedBox(width: 10),
              Expanded(child: _text('voter_list_no', 'voter_no')),
            ]),
            DropdownButtonFormField<String>(
              initialValue: v['status'], decoration: InputDecoration(labelText: 'status'.tr),
              items: [for (final s in ['active', 'shifted', 'deceased']) DropdownMenuItem(value: s, child: Text(s.tr))],
              onChanged: (s) => setState(() => v['status'] = s),
            ),
            const SizedBox(height: 12),
            _text('notes', 'notes', lines: 3),
            const SizedBox(height: 8),
            FilledButton(onPressed: _busy ? null : _save, child: Text('save'.tr)),
          ]),
        ),
      );
}
