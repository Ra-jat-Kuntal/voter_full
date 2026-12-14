import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'api.dart';
import 'theme.dart';
import 'widgets.dart';

/// Bottom sheet that searches areas in the caller's scope. Levels: 0 district, 1 tehsil, 2 village.
Future<Map?> pickArea({int? level = 2, String? title}) => Get.bottomSheet<Map>(
      _AreaPicker(level: level, title: title ?? 'village'.tr), isScrollControlled: true);

class _AreaPicker extends StatefulWidget {
  final int? level;
  final String title;
  const _AreaPicker({this.level, required this.title});
  @override
  State<_AreaPicker> createState() => _AreaPickerState();
}

class _AreaPickerState extends State<_AreaPicker> {
  List _rows = [];
  Timer? _deb;
  @override
  void initState() { super.initState(); _search(''); }
  void _search(String q) {
    _deb?.cancel();
    _deb = Timer(const Duration(milliseconds: 250), () async {
      final r = await guard(() => Api.i.get('/areas/search', {'q': q, 'level': widget.level}));
      if (mounted && r != null) setState(() => _rows = r);
    });
  }
  @override
  Widget build(BuildContext context) => SizedBox(
        height: MediaQuery.of(context).size.height * .75,
        child: Column(children: [
          Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          SearchBox(hint: 'search_place'.tr, onChanged: _search),
          Expanded(child: ListView(children: [
            for (final a in _rows)
              ListTile(
                leading: Icon(areaIcon(a['level']), color: context.pal.muted),
                title: Text(a['name']),
                subtitle: a['path'] == null ? null : Text(a['path'], style: TextStyle(color: context.pal.muted)),
                onTap: () => Get.back(result: a),
              ),
          ])),
        ]),
      );
}

/// Pick a team member (employees in scope by default).
Future<Map?> pickUser({String role = 'employee'}) async {
  final users = await guard(() => Api.i.get('/users', {'role': role}));
  if (users == null) return null;
  return Get.bottomSheet<Map>(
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
