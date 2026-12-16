import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'api.dart';
import 'theme.dart';

// ---------------------------------------------------------------- helpers
final _num = NumberFormat.decimalPattern('en_IN');
String fmtNum(num? n) => n == null ? '–' : _num.format(n);
String fmtDate(String? iso) {
  if (iso == null) return '–';
  final d = DateTime.tryParse(iso);
  return d == null ? iso : DateFormat('d MMM yyyy').format(d.toLocal());
}
String fmtDateTime(String? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso);
  return d == null ? '–' : DateFormat('d MMM, h:mm a').format(d.toLocal());
}
String fmtTime(String? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso);
  return d == null ? '' : DateFormat('h:mm a').format(d.toLocal());
}
String ago(String? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso);
  if (d == null) return '';
  final s = DateTime.now().difference(d);
  if (s.inMinutes < 1) return 'now';
  if (s.inHours < 1) return '${s.inMinutes}m';
  if (s.inDays < 1) return '${s.inHours}h';
  if (s.inDays < 7) return '${s.inDays}d';
  return DateFormat('d MMM').format(d.toLocal());
}

void toast(String msg) => Get.showSnackbar(GetSnackBar(
      message: msg, duration: const Duration(seconds: 3), borderRadius: 30, margin: const EdgeInsets.fromLTRB(16, 0, 16, 110),
      snackPosition: SnackPosition.BOTTOM,
    ));

/// Runs an API call and shows its error as a toast. Returns null on failure.
Future<T?> guard<T>(Future<T> Function() f) async {
  try {
    return await f();
  } on ApiError catch (e) {
    toast(e.message);
  } catch (e) {
    toast('$e');
  }
  return null;
}

// ---------------------------------------------------------------- background
/// Pale blue → off-white gradient with soft colour glows (lime/sky), like the reference.
class Backdrop extends StatelessWidget {
  final Widget child;
  const Backdrop({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: p.background)),
      child: Stack(children: [
        Positioned(top: -120, right: -80, child: _Glow(color: p.sky.withValues(alpha: dark ? .25 : .45), size: 320)),
        Positioned(top: 260, left: -140, child: _Glow(color: p.lime.withValues(alpha: dark ? .10 : .18), size: 300)),
        Positioned.fill(child: child),
      ]),
    );
  }
}

class _Glow extends StatelessWidget {
  final Color color;
  final double size;
  const _Glow({required this.color, required this.size});
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(width: size, height: size,
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]))),
      );
}

/// Scaffold with the gradient backdrop, the round-button top bar and safe padding for the floating nav.
class AppPage extends StatelessWidget {
  final String title;
  final Widget body;
  final Widget? action;
  final bool back;
  final Widget? fab;
  const AppPage({super.key, required this.title, required this.body, this.action, this.back = true, this.fab});
  @override
  Widget build(BuildContext context) => Backdrop(
        child: Scaffold(
          floatingActionButton: fab,
          body: SafeArea(
            bottom: false,
            child: Column(children: [
              TopBar(title: title, back: back && Navigator.of(context).canPop(), action: action),
              Expanded(child: body),
            ]),
          ),
        ),
      );
}

class TopBar extends StatelessWidget {
  final String title;
  final bool back;
  final Widget? action;
  const TopBar({super.key, required this.title, this.back = false, this.action});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Row(children: [
          SizedBox(width: 46, child: back ? RoundButton(icon: Icons.chevron_left_rounded, onTap: () => Navigator.of(context).maybePop()) : null),
          Expanded(child: Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge, overflow: TextOverflow.ellipsis)),
          SizedBox(width: 46, child: action),
        ]),
      );
}

class RoundButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final bool filled;
  final int badge;
  final String? tooltip;
  const RoundButton({super.key, required this.icon, this.onTap, this.filled = false, this.badge = 0, this.tooltip});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final btn = Material(
      color: filled ? p.ink : p.glass,
      shape: CircleBorder(side: BorderSide(color: filled ? Colors.transparent : p.glassBorder)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(width: 46, height: 46, child: Icon(icon, size: 22, color: filled ? p.onInk : p.text)),
      ),
    );
    final w = badge > 0
        ? Stack(clipBehavior: Clip.none, children: [
            btn,
            Positioned(right: 9, top: 9, child: Container(width: 9, height: 9, decoration: BoxDecoration(color: p.coral, shape: BoxShape.circle))),
          ])
        : btn;
    return tooltip == null ? w : Tooltip(message: tooltip!, child: w);
  }
}

// ---------------------------------------------------------------- cards
class Glass extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double radius;
  final VoidCallback? onTap;
  final Color? color;
  const Glass({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.margin = EdgeInsets.zero, this.radius = 26, this.onTap, this.color});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final r = BorderRadius.circular(radius);
    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: r, boxShadow: [BoxShadow(color: p.shadow, blurRadius: 24, offset: const Offset(0, 10))]),
        child: Frost(
          radius: r,
          child: Material(
            color: color ?? p.glass,
            shape: RoundedRectangleBorder(borderRadius: r, side: BorderSide(color: p.glassBorder)),
            child: InkWell(borderRadius: r, onTap: onTap, child: Padding(padding: padding, child: child)),
          ),
        ),
      ),
    );
  }
}

/// Big number card: "Task performance metrics / 2,794 / [43%]".
class MetricCard extends StatelessWidget {
  final String label;
  final num? value;
  final String? badge;
  final Color? badgeColor;
  final Widget? footer;
  final IconData? icon;
  final VoidCallback? onTap;
  const MetricCard({super.key, required this.label, required this.value, this.badge, this.badgeColor, this.footer, this.icon, this.onTap});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Glass(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label, style: Theme.of(context).textTheme.titleMedium)),
          if (icon != null) Icon(icon, size: 20, color: p.muted),
          if (badge != null && icon == null) Tag(badge!, outline: badgeColor == null, color: badgeColor),
        ]),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Text(fmtNum(value), style: Theme.of(context).textTheme.headlineLarge?.copyWith(fontSize: 40, height: 1)),
          if (badge != null && icon != null) ...[const SizedBox(width: 10), Tag(badge!, color: badgeColor)],
        ]),
        if (footer != null) ...[const SizedBox(height: 14), footer!],
      ]),
    );
  }
}

class Tag extends StatelessWidget {
  final String text;
  final Color? color;
  final bool outline;
  const Tag(this.text, {super.key, this.color, this.outline = false});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final bg = outline ? Colors.transparent : (color ?? p.lime);
    final fg = outline ? p.muted : (ThemeData.estimateBrightnessForColor(bg) == Brightness.dark ? Colors.white : const Color(0xFF1A1D16));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(30), border: outline ? Border.all(color: p.track.withValues(alpha: .4)) : null),
      child: Text(text, style: TextStyle(fontSize: 12, color: fg, fontWeight: FontWeight.w500)),
    );
  }
}

/// Segmented amber bar with a % label (from the "Public messages sent" card).
class SegmentBar extends StatelessWidget {
  final double ratio;
  final Color? color;
  final String? label;
  const SegmentBar({super.key, required this.ratio, this.color, this.label});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    const n = 12;
    final on = (ratio.clamp(0, 1) * n).round();
    return Container(
      height: 30, padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: p.track, borderRadius: BorderRadius.circular(30)),
      child: Row(children: [
        for (var i = 0; i < n; i++)
          Expanded(child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: i < on ? (color ?? p.amber) : p.track,
              borderRadius: BorderRadius.horizontal(left: Radius.circular(i == 0 ? 20 : 3), right: Radius.circular(i == n - 1 ? 20 : 3)),
            ),
          )),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(label ?? '${(ratio * 100).round()}%', style: TextStyle(fontSize: 12, color: p.muted))),
      ]),
    );
  }
}

/// Lime pill + tick marks + value (from "Time tracking  |||||  967h34m").
class TickTrack extends StatelessWidget {
  final String label;
  final String value;
  final double ratio;
  const TickTrack({super.key, required this.label, required this.value, required this.ratio});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      height: 44, padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: p.track, borderRadius: BorderRadius.circular(30)),
      child: LayoutBuilder(builder: (c, box) {
        final w = math.max(110.0, box.maxWidth * ratio.clamp(0.0, 1.0));
        return Row(children: [
          Container(width: math.min(w, box.maxWidth - 90), alignment: Alignment.center,
              decoration: BoxDecoration(color: p.lime, borderRadius: BorderRadius.circular(30)),
              child: Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFF1A1D16), fontWeight: FontWeight.w500), overflow: TextOverflow.ellipsis)),
          Expanded(child: CustomPaint(painter: _Ticks(p.muted.withValues(alpha: .5)), child: const SizedBox.expand())),
          Container(padding: const EdgeInsets.symmetric(horizontal: 12), height: double.infinity, alignment: Alignment.center,
              decoration: BoxDecoration(color: p.glass, borderRadius: BorderRadius.circular(30), border: Border.all(color: p.glassBorder)),
              child: Text(value, style: const TextStyle(fontSize: 13))),
        ]);
      }),
    );
  }
}

class _Ticks extends CustomPainter {
  final Color c;
  _Ticks(this.c);
  @override
  void paint(Canvas canvas, Size s) {
    final paint = Paint()..color = c..strokeWidth = 1;
    final rnd = math.Random(4);
    for (double x = 6; x < s.width - 4; x += 4) {
      final h = 6 + rnd.nextDouble() * (s.height - 18);
      canvas.drawLine(Offset(x, (s.height - h) / 2), Offset(x, (s.height + h) / 2), paint);
    }
  }
  @override
  bool shouldRepaint(covariant _Ticks old) => old.c != c;
}

// ---------------------------------------------------------------- chips & inputs
class PillChips<T> extends StatelessWidget {
  final List<(T, String)> items;
  final T selected;
  final ValueChanged<T> onSelect;
  final EdgeInsets padding;
  const PillChips({super.key, required this.items, required this.selected, required this.onSelect, this.padding = const EdgeInsets.symmetric(horizontal: 16)});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal, padding: padding, itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final (v, label) = items[i];
          final on = v == selected;
          return Material(
            color: on ? p.ink : p.glass,
            shape: StadiumBorder(side: BorderSide(color: on ? Colors.transparent : p.glassBorder)),
            child: InkWell(
              customBorder: const StadiumBorder(), onTap: () => onSelect(v),
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Center(child: Text(label, style: TextStyle(color: on ? p.onInk : p.text, fontSize: 13.5)))),
            ),
          );
        },
      ),
    );
  }
}

class SearchBox extends StatelessWidget {
  final String hint;
  final ValueChanged<String> onChanged;
  final TextEditingController? controller;
  final Widget? trailing;
  const SearchBox({super.key, required this.hint, required this.onChanged, this.controller, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: TextField(
          controller: controller, onChanged: onChanged, textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: hint, prefixIcon: Icon(Icons.search_rounded, color: context.pal.muted), suffixIcon: trailing,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide(color: context.pal.glassBorder)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide(color: context.pal.glassBorder)),
          ),
        ),
      );
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
        child: Row(children: [Expanded(child: Text(text, style: Theme.of(context).textTheme.titleLarge)), ?trailing]),
      );
}

class Avatar extends StatelessWidget {
  final String name;
  final double size;
  final Color? ring;
  const Avatar(this.name, {super.key, this.size = 42, this.ring});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final colors = [p.lime, p.amber, p.sky, p.rose];
    final initials = name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w.characters.first.toUpperCase()).join();
    return Container(
      width: size, height: size, alignment: Alignment.center,
      decoration: BoxDecoration(color: colors[name.hashCode.abs() % colors.length].withValues(alpha: .9), shape: BoxShape.circle,
          border: ring == null ? null : Border.all(color: ring!, width: 2.5)),
      child: Text(initials, style: TextStyle(fontWeight: FontWeight.w600, fontSize: size * .36, color: const Color(0xFF1A1D16))),
    );
  }
}

Color statusColor(BuildContext c, String? s) {
  final p = c.pal;
  return switch (s) {
    'open' || 'pending' || 'proposed' => p.amber,
    'in_progress' || 'ongoing' => p.sky,
    'resolved' || 'done' || 'completed' || 'active' => p.lime,
    'closed' || 'shifted' => p.track.withValues(alpha: .5),
    'deceased' => p.rose,
    _ => p.track,
  };
}

class StatusTag extends StatelessWidget {
  final String status;
  const StatusTag(this.status, {super.key});
  @override
  Widget build(BuildContext context) => Tag(status.tr, color: statusColor(context, status));
}

// ---------------------------------------------------------------- states
class Empty extends StatelessWidget {
  final String? text;
  final IconData icon;
  const Empty({super.key, this.text, this.icon = Icons.inbox_outlined});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(40),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 40, color: context.pal.muted),
          const SizedBox(height: 10),
          Text(text ?? 'no_items'.tr, textAlign: TextAlign.center, style: TextStyle(color: context.pal.muted)),
        ]),
      );
}

/// FutureBuilder with loading, error + retry, and pull to refresh.
class Loader<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(BuildContext, T, Future<void> Function() reload) builder;
  const Loader({super.key, required this.load, required this.builder});
  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  late Future<T> _f = widget.load();
  Future<void> reload() async {
    final f = widget.load();
    setState(() => _f = f);
    await f.catchError((_) => null as T);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _f,
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (s.hasError) {
            return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Empty(text: '${s.error}', icon: Icons.cloud_off_rounded),
              OutlinedButton(onPressed: reload, child: Text('retry'.tr)),
            ]));
          }
          return RefreshIndicator(onRefresh: reload, child: widget.builder(c, s.data as T, reload));
        },
      );
}

/// Bottom padding so content clears the floating nav.
const navClearance = 120.0;

/// Solid surface for sheets and dialogs: the frosted card colour laid over the
/// page colour, so nothing behind it shows through in light or dark mode.
Color sheetColor(Palette p) => Color.alphaBlend(p.glass, p.background.last); // same as the theme's sheet colour

/// Opens a modal bottom sheet on a solid surface. Use this instead of
/// Get.bottomSheet, whose default background is transparent.
///
/// GetX already lifts the sheet above the keyboard, so sheet content must not
/// pad for MediaQuery.viewInsets again; it should scroll instead. The sheet is
/// capped below the status bar, and a fixed-height child is shrunk to fit.
Future<T?> showSheet<T>(Widget child) => Get.bottomSheet<T>(
      Builder(builder: (context) {
        final mq = MediaQuery.of(context);
        // Room left above the keyboard and below the status bar, less the drag
        // handle the sheet draws above this content.
        final maxH = math.max(0.0, mq.size.height - mq.viewInsets.bottom - mq.padding.top - 12 - kMinInteractiveDimension);
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: MediaQuery.removePadding(context: context, removeTop: true, child: SafeArea(top: false, child: child)),
        );
      }),
      backgroundColor: sheetColor(Get.context!.pal),
      isScrollControlled: true,
      ignoreSafeArea: false,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    );
