import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/session.dart';
import '../core/api.dart';
import '../core/pickers.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'misc_views.dart';

/// District > Tehsil > Village browser.
/// At the top it lists districts (super admin) or the admin's own area; tapping drills down.
/// Super admins and admins add tehsils under a district and villages under a tehsil from here.
class AreaBrowser extends StatefulWidget {
  final int? rootId;
  final String? rootName;
  final int? rootLevel;
  final bool tab;
  const AreaBrowser({super.key, this.rootId, this.rootName, this.rootLevel, this.tab = false});
  @override
  State<AreaBrowser> createState() => _AreaBrowserState();
}

class _AreaBrowserState extends State<AreaBrowser> {
  Key _k = UniqueKey();
  String _q = '';
  List? _villageHits;
  Timer? _deb;
  List _crumbs = [];

  int get _childLevel => widget.rootId == null ? 0 : (widget.rootLevel ?? 0) + 1;
  String get _addLabel => ['add_districts', 'add_tehsils', 'add_villages'][_childLevel.clamp(0, 2)].tr;
  bool get _canAdd {
    final s = Session.to;
    if (!s.isManager || _childLevel > 2) return false;
    if (widget.rootId == null) return s.isSuper; // only super admins add districts
    if (s.isSuper) return true;
    // admins: only inside their own area
    return _crumbs.any((c) => c['id'] == s.user.value?['scope_area_id']);
  }

  @override
  void initState() {
    super.initState();
    if (widget.rootId != null) {
      Api.i.get('/areas/${widget.rootId}').then((a) { if (mounted) setState(() => _crumbs = a['breadcrumb']); }).catchError((_) {});
    }
  }

  void _reload() => setState(() => _k = UniqueKey());

  void _search(String v) {
    setState(() => _q = v.trim().toLowerCase());
    _deb?.cancel();
    if (widget.rootId != null || v.trim().length < 2) { setState(() => _villageHits = null); return; }
    // At the top level the search box also finds villages anywhere in your area.
    _deb = Timer(const Duration(milliseconds: 300), () async {
      final r = await guard(() => Api.i.get('/areas/search', {'q': v.trim(), 'level': 2}));
      if (mounted) setState(() => _villageHits = r);
    });
  }

  Future<void> _add() async {
    final c = TextEditingController();
    final ok = await Get.dialog<bool>(AlertDialog(
      title: Text(_addLabel),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (widget.rootName != null) Text('${levelName(widget.rootLevel)}: ${widget.rootName}', style: TextStyle(color: context.pal.muted)),
        const SizedBox(height: 10),
        TextField(controller: c, maxLines: 8, minLines: 4, autofocus: true, decoration: InputDecoration(hintText: 'one_per_line'.tr)),
      ]),
      actions: [TextButton(onPressed: () => Get.back(result: false), child: Text('cancel'.tr)), FilledButton(onPressed: () => Get.back(result: true), child: Text('save'.tr))],
    ));
    final names = c.text.split(RegExp(r'[\n,]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (ok != true || names.isEmpty) return;
    final r = await guard(() => Api.i.post('/areas/bulk', {'parent_id': widget.rootId, 'names': names}));
    if (r != null) {
      toast('${'added'.tr}: ${r['created']} ${(['districts', 'tehsils', 'villages'][_childLevel]).tr.toLowerCase()}${r['skipped'] > 0 ? ' · ${r['skipped']} ${'already_existed'.tr}' : ''}');
      _reload();
    }
  }

  Future<void> _rename(Map a) async {
    final c = TextEditingController(text: a['name']);
    final hi = TextEditingController(text: a['name_hi'] ?? '');
    final ok = await Get.dialog<bool>(AlertDialog(
      title: Text('rename'.tr),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: c, decoration: const InputDecoration(labelText: 'English')),
        const SizedBox(height: 10),
        TextField(controller: hi, decoration: const InputDecoration(labelText: 'हिन्दी')),
      ]),
      actions: [TextButton(onPressed: () => Get.back(result: false), child: Text('cancel'.tr)), FilledButton(onPressed: () => Get.back(result: true), child: Text('save'.tr))],
    ));
    if (ok == true && c.text.trim().isNotEmpty) {
      await guard(() => Api.i.patch('/areas/${a['id']}', {'name': c.text.trim(), 'name_hi': hi.text.trim().isEmpty ? null : hi.text.trim()}));
      _reload();
    }
  }

  Future<void> _delete(Map a) async {
    final ok = await Get.dialog<bool>(AlertDialog(title: Text('delete_area_q'.tr), content: Text(a['name']), actions: [
      TextButton(onPressed: () => Get.back(result: false), child: Text('cancel'.tr)),
      FilledButton(onPressed: () => Get.back(result: true), child: Text('delete'.tr)),
    ]));
    if (ok == true && await guard(() => Api.i.delete('/areas/${a['id']}')) != null) _reload();
  }

  void _open(Map a) {
    if (a['level'] == 2) {
      Get.to(() => VillageProfile(id: a['id']));
    } else {
      Get.to(() => AreaBrowser(rootId: a['id'], rootName: a['name'], rootLevel: a['level']), preventDuplicates: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = Session.to;
    final hi = s.lang.value == 'hi';
    return AppPage(
      title: widget.rootName ?? 'areas'.tr,
      back: !widget.tab,
      action: _canAdd ? RoundButton(icon: Icons.add_rounded, tooltip: _addLabel, onTap: _add) : null,
      body: Column(children: [
        if (_crumbs.isNotEmpty)
          SizedBox(
            height: 34,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 20), children: [
              for (var i = 0; i < _crumbs.length; i++) ...[
                if (i > 0) Icon(Icons.chevron_right_rounded, size: 18, color: p.muted),
                Center(child: Text('${_crumbs[i]['name']}', style: TextStyle(color: i == _crumbs.length - 1 ? p.text : p.muted, fontWeight: i == _crumbs.length - 1 ? FontWeight.w600 : null))),
              ],
              const SizedBox(width: 8),
              Center(child: Tag(levelName(widget.rootLevel), outline: true)),
            ]),
          ),
        SearchBox(hint: widget.rootId == null ? 'search_place'.tr : (_childLevel == 1 ? 'search_tehsil'.tr : 'search_place'.tr), onChanged: _search),
        const SizedBox(height: 8),
        Expanded(child: Loader<List>(
          key: _k,
          load: () async => await Api.i.get('/areas', {'parent_id': widget.rootId}),
          builder: (c, rows, reload) {
            final list = rows.where((a) => _q.isEmpty || (a['name'] as String).toLowerCase().contains(_q) || ((a['name_hi'] ?? '') as String).contains(_q)).toList();
            final max = rows.fold<num>(1, (m, a) => a['contacts'] > m ? a['contacts'] : m);
            final emptyText = _childLevel == 1 ? 'no_children_tehsil'.tr : _childLevel == 2 ? 'no_children_village'.tr : 'no_districts'.tr;
            return ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, widget.tab ? navClearance : 40), children: [
              if (_villageHits != null && _villageHits!.isNotEmpty) ...[
                SectionTitle('villages'.tr),
                for (final v in _villageHits!)
                  Glass(margin: const EdgeInsets.only(bottom: 8), radius: 22, onTap: () => Get.to(() => VillageProfile(id: v['id'])), child: Row(children: [
                    Icon(Icons.home_work_outlined, color: p.muted), const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(v['name'], style: const TextStyle(fontWeight: FontWeight.w500)),
                      Text(v['path'] ?? '', style: TextStyle(color: p.muted, fontSize: 12)),
                    ])),
                  ])),
                SectionTitle(levelName(_childLevel)),
              ],
              if (list.isEmpty)
                Glass(child: Column(children: [
                  Empty(text: emptyText, icon: areaIcon(_childLevel)),
                  if (_canAdd) FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add_rounded), label: Text(_addLabel)),
                ])),
              for (final a in list)
                Glass(
                  margin: const EdgeInsets.only(bottom: 10), radius: 22, padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                  onTap: () => _open(a),
                  child: Row(children: [
                    Container(width: 44, height: 44, decoration: BoxDecoration(color: [p.sky, p.amber, p.lime][a['level']], shape: BoxShape.circle),
                        child: Icon(areaIcon(a['level']), color: const Color(0xFF1A1D16), size: 20)),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(hi && a['name_hi'] != null ? a['name_hi'] : a['name'], style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
                      const SizedBox(height: 2),
                      Text([
                        if (a['level'] < 2) '${a['children']} ${(a['level'] == 0 ? 'tehsils' : 'villages').tr.toLowerCase()}',
                        '${fmtNum(a['contacts'])} ${'contacts'.tr.toLowerCase()}',
                      ].join(' · '), style: TextStyle(color: p.muted, fontSize: 12.5)),
                      const SizedBox(height: 6),
                      ClipRRect(borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(value: a['contacts'] / max, minHeight: 5, backgroundColor: p.track, color: p.amber)),
                    ])),
                    if (s.isManager && (s.isSuper || a['id'] != s.user.value?['scope_area_id']))
                      PopupMenuButton<String>(
                        icon: Icon(Icons.more_vert_rounded, color: p.muted),
                        onSelected: (v) => v == 'rename' ? _rename(a) : _delete(a),
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'rename', child: Text('rename'.tr)),
                          PopupMenuItem(value: 'delete', child: Text('delete'.tr)),
                        ],
                      )
                    else
                      Icon(Icons.chevron_right_rounded, color: p.muted),
                  ]),
                ),
              if (list.isNotEmpty && _canAdd)
                Padding(padding: const EdgeInsets.only(top: 6), child: OutlinedButton.icon(onPressed: _add, icon: const Icon(Icons.add_rounded), label: Text(_addLabel))),
            ]);
          },
        )),
      ]),
    );
  }
}
