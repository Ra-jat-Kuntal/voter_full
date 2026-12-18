import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'api.dart';
import 'theme.dart';
import 'widgets.dart';

/// Pick one area. [level] says which areas can be chosen: 2 villages only (the
/// default), 1 tehsils, 0 districts, null any level. The sheet browses
/// District > Tehsil > Village; the arrow on a row opens the areas under it.
Future<Map?> pickArea({int? level = 2, String? title}) async {
  final r = await showSheet<List<Map>>(_AreaTree(level: level, title: title ?? 'village'.tr, multi: false));
  return r == null || r.isEmpty ? null : r.first;
}

/// Tick several areas, at any level. Returns null when the sheet is dismissed.
Future<List<Map>?> pickAreas({List<Map> initial = const [], String? title}) =>
    showSheet<List<Map>>(_AreaTree(level: null, title: title ?? 'area'.tr, multi: true, initial: initial));

class _AreaTree extends StatefulWidget {
  final int? level;
  final String title;
  final bool multi;
  final List<Map> initial;
  const _AreaTree({this.level, required this.title, required this.multi, this.initial = const []});
  @override
  State<_AreaTree> createState() => _AreaTreeState();
}

class _AreaTreeState extends State<_AreaTree> {
  final _path = <Map>[]; // the areas opened so far, top first
  final _search = TextEditingController();
  late final Map<int, Map> _picked = {for (final a in widget.initial) a['id'] as int: a};
  List _rows = [];
  bool _loading = true;
  Timer? _deb;

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _deb?.cancel(); _search.dispose(); super.dispose(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    final q = _search.text.trim();
    final r = await guard(() => q.isNotEmpty
        ? Api.i.get('/areas/search', {'q': q, 'level': widget.level})
        : Api.i.get('/areas', {'parent_id': _path.isEmpty ? null : _path.last['id']}));
    if (mounted) setState(() { _rows = r ?? []; _loading = false; });
  }

  void _onSearch(String _) {
    _deb?.cancel();
    _deb = Timer(const Duration(milliseconds: 300), _load);
  }

  bool _canPick(Map a) => widget.level == null || a['level'] == widget.level;
  bool _hasKids(Map a) => (a['level'] ?? 2) < 2 && (a['children'] == null || a['children'] > 0);

  void _open(Map a) {
    _search.clear();
    if (a['path'] != null) {
      // From search results: rebuild the path so the breadcrumb is right.
      _path..clear()..add({'id': a['id'], 'name': a['name'], 'level': a['level'], 'path': a['path']});
    } else {
      _path.add(a);
    }
    _load();
  }

  void _up() { _path.removeLast(); _load(); }

  void _toggle(Map a) => setState(() {
        final id = a['id'] as int;
        if (_picked.remove(id) == null) _picked[id] = {'id': id, 'name': a['name'], 'level': a['level']};
      });

  String _crumb() {
    if (_path.isEmpty) return '';
    final first = _path.first['path'] as String?;
    return [?first, ..._path.map((a) => a['name'])].join(' / ');
  }

  String _sub(Map a) {
    if (a['path'] != null) return a['path'];
    final parts = [levelName(a['level'])];
    if (a['children'] is int && (a['level'] ?? 2) < 2) parts.add('${a['children']} ${(a['level'] == 0 ? 'tehsils' : 'villages').tr}');
    if (a['contacts'] is int) parts.add('${a['contacts']} ${'contacts'.tr}');
    return parts.where((x) => x.isNotEmpty).join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SizedBox(
      height: MediaQuery.of(context).size.height * .8,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(widget.title, style: Theme.of(context).textTheme.titleLarge)),
            if (widget.multi) FilledButton(onPressed: () => Get.back(result: _picked.values.toList()),
                child: Text(_picked.isEmpty ? 'done'.tr : '${'done'.tr} (${_picked.length})')),
          ]),
          const SizedBox(height: 12),
          SearchBox(hint: (widget.level == 2 ? 'search_place' : 'search').tr, controller: _search, onChanged: _onSearch),
          if (widget.multi && _picked.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final a in _picked.values) InputChip(label: Text(a['name']), avatar: Icon(areaIcon(a['level']), size: 16), onDeleted: () => _toggle(a)),
              ]),
            ),
          if (_path.isNotEmpty && _search.text.trim().isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                IconButton(icon: const Icon(Icons.arrow_back_rounded), tooltip: 'back', onPressed: _up),
                Expanded(child: Text(_crumb(), style: TextStyle(color: p.muted), overflow: TextOverflow.ellipsis)),
              ]),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _rows.isEmpty
                    ? const Empty()
                    : ListView.builder(
                        itemCount: _rows.length,
                        itemBuilder: (context, i) {
                          final a = _rows[i] as Map;
                          final pick = _canPick(a), kids = _hasKids(a);
                          return ListTile(
                            contentPadding: const EdgeInsets.only(left: 4),
                            leading: widget.multi
                                ? Checkbox(value: _picked.containsKey(a['id']), onChanged: (_) => _toggle(a))
                                : Icon(areaIcon(a['level']), color: pick ? p.text : p.muted),
                            title: Text(a['name']),
                            subtitle: Text(_sub(a), style: TextStyle(color: p.muted), overflow: TextOverflow.ellipsis),
                            trailing: kids ? IconButton(icon: const Icon(Icons.chevron_right_rounded), tooltip: 'open', onPressed: () => _open(a)) : null,
                            onTap: pick
                                ? () => widget.multi ? _toggle(a) : Get.back(result: [a])
                                : kids ? () => _open(a) : null,
                          );
                        },
                      ),
          ),
        ]),
      ),
    );
  }
}

/// Pick a team member (employees in scope by default).
Future<Map?> pickUser({String role = 'employee'}) async {
  final users = await guard(() => Api.i.get('/users', {'role': role}));
  if (users == null) return null;
  return showSheet<Map>(
    SizedBox(
      height: 420,
      child: ListView(children: [
        for (final u in users.where((u) => u['active'] == true))
          ListTile(leading: Avatar(u['name'], size: 36), title: Text(u['name']), subtitle: Text(u['scope_name'] ?? ''), onTap: () => Get.back(result: u)),
      ]),
    ),
  );
}

Future<DateTime?> pickDate(BuildContext context, {DateTime? initial, DateTime? first, DateTime? last}) => showDatePicker(
      context: context, initialDate: initial ?? DateTime.now(), firstDate: first ?? DateTime(1900), lastDate: last ?? DateTime(2100));

Future<DateTime?> pickDateTime(BuildContext context, {DateTime? initial}) async {
  final d = await pickDate(context, initial: initial, first: DateTime.now().subtract(const Duration(days: 365)));
  if (d == null || !context.mounted) return null;
  final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial ?? DateTime.now().add(const Duration(hours: 1))));
  if (t == null) return null;
  return DateTime(d.year, d.month, d.day, t.hour, t.minute);
}

/// Read-only field that opens a picker.
class PickerField extends StatelessWidget {
  final String label;
  final String? value;
  final IconData icon;
  final VoidCallback onTap;
  const PickerField({super.key, required this.label, required this.value, required this.onTap, this.icon = Icons.expand_more_rounded});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap, borderRadius: BorderRadius.circular(18),
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, suffixIcon: Icon(icon)),
          child: Text(value ?? '', style: const TextStyle(fontSize: 16)),
        ),
      );
}

/// District / Tehsil / Village labels and icons (levels 0, 1, 2).
const _levelKeys = ['district', 'tehsil', 'village'];
String levelName(int? level) => level == null || level < 0 || level > 2 ? '' : _levelKeys[level].tr;
IconData areaIcon(int? level) => switch (level) { 0 => Icons.account_balance_outlined, 1 => Icons.map_outlined, _ => Icons.home_work_outlined };
