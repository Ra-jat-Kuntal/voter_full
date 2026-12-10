import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voter_crm/core/theme.dart';
import 'package:voter_crm/core/widgets.dart';

void main() {
  for (final b in Brightness.values) {
    testWidgets('glass card and chips render in $b mode', (t) async {
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(b),
        home: Backdrop(child: Scaffold(body: Column(children: [
          const MetricCard(label: 'Total contacts', value: 274910, badge: '+120'),
          PillChips<String>(items: const [('a', 'All'), ('m', 'Male')], selected: 'a', onSelect: (_) {}),
          const SegmentBar(ratio: .31),
        ]))),
      ));
      expect(find.text('2,74,910'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('31%'), findsOneWidget);
    });
  }
}
