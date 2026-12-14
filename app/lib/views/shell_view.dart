import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/session.dart';
import '../core/theme.dart';
import 'home_view.dart';
import 'contacts_view.dart';
import 'complaints_view.dart';
import 'calendar_view.dart';
import 'tasks_view.dart';
import 'more_view.dart';
import 'areas_view.dart';

class ShellView extends StatefulWidget {
  const ShellView({super.key});
  @override
  State<ShellView> createState() => _ShellViewState();
}

class _ShellViewState extends State<ShellView> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    Session.to.refreshUnread();
  }

  @override
  Widget build(BuildContext context) {
    final s = Session.to;
    // Employees get a simplified app with only their own work.
    final tabs = s.isEmployee
        ? <(IconData, String, Widget)>[
            (Icons.home_outlined, 'home', const EmployeeHome()),
            (Icons.checklist_rounded, 'tasks', const TasksView()),
            (Icons.report_outlined, 'complaints', const ComplaintsView()),
            (Icons.calendar_month_outlined, 'calendar', const CalendarView()),
            (Icons.more_horiz_rounded, 'more', const MoreView()),
          ]
        : <(IconData, String, Widget)>[
            (Icons.home_outlined, 'home', const HomeView()),
            (Icons.groups_2_outlined, 'contacts', const ContactsView()),
            (Icons.map_outlined, 'areas', const AreaBrowser(tab: true)),
            (Icons.report_outlined, 'complaints', const ComplaintsView()),
            (Icons.calendar_month_outlined, 'calendar', const CalendarView()),
            (Icons.more_horiz_rounded, 'more', const MoreView()),
          ];
    return Stack(children: [
      IndexedStack(index: _tab, children: [for (final t in tabs) t.$3]),
      // (the bell badge refreshes whenever the tab changes)
      Positioned(
        left: 0, right: 0, bottom: 0,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Center(child: FloatingNav(icons: [for (final t in tabs) (t.$1, t.$2.tr)], index: _tab, onTap: (i) { setState(() => _tab = i); s.refreshUnread(); })),
          ),
        ),
      ),
    ]);
  }
}

/// The pill-shaped floating nav: glass capsule with round buttons, the active one filled.
class FloatingNav extends StatelessWidget {
  final List<(IconData, String)> icons;
  final int index;
  final ValueChanged<int> onTap;
  const FloatingNav({super.key, required this.icons, required this.index, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final r = BorderRadius.circular(40);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: r, boxShadow: [BoxShadow(color: p.shadow.withValues(alpha: .25), blurRadius: 30, offset: const Offset(0, 12))]),
      child: Frost(
        radius: r,
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(color: p.glass, borderRadius: r, border: Border.all(color: p.glassBorder)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < icons.length; i++)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: icons.length > 5 ? 2 : 3),
                child: Tooltip(
                  message: icons[i].$2,
                  child: Semantics(
                    selected: i == index, button: true, label: icons[i].$2,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOut,
                      width: icons.length > 5 ? 48 : 54, height: icons.length > 5 ? 48 : 54,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == index ? p.ink : p.glass,
                        border: Border.all(color: i == index ? Colors.transparent : p.glassBorder),
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => onTap(i),
                          child: Icon(icons[i].$1, color: i == index ? p.onInk : p.text, size: 23),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
