import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:voter_crm/core/theme.dart';
import 'package:voter_crm/core/widgets.dart';

/// A form sheet shaped like "Add team member": a title and several fields.
Widget _form() => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Add member'),
        for (final l in ['Name', 'Email', 'Mobile', 'Password', 'Notes', 'Area'])
          Padding(padding: const EdgeInsets.only(bottom: 10), child: TextField(key: Key(l), decoration: InputDecoration(labelText: l))),
        FilledButton(onPressed: () {}, child: const Text('Save')),
      ])),
    );

void main() {
  for (final b in Brightness.values) {
    testWidgets('sheet is opaque and stays above the keyboard in $b mode', (t) async {
      t.view.physicalSize = const Size(1080, 2280); // a common phone, 360 x 760 dp
      t.view.devicePixelRatio = 3;
      t.view.padding = const FakeViewPadding(top: 72); // status bar
      addTearDown(t.view.reset);
      await t.pumpWidget(GetMaterialApp(theme: buildTheme(b), home: const Scaffold(body: SizedBox())));
      showSheet(_form());
      await t.pumpAndSettle();

      final sheet = t.widget<BottomSheet>(find.byType(BottomSheet));
      expect(sheet.backgroundColor!.a, 1.0, reason: 'sheet must not be see-through');

      // Keyboard opens: 300 dp.
      t.view.viewInsets = const FakeViewPadding(bottom: 900);
      await t.tap(find.byKey(const Key('Name')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      final rect = t.getRect(find.byType(BottomSheet));
      expect(rect.top, greaterThanOrEqualTo(24), reason: 'sheet stays below the status bar');
      expect(rect.bottom, lessThanOrEqualTo(760 - 300 + .5), reason: 'sheet sits on top of the keyboard');
      // The focused field is visible inside the sheet, not pushed off it.
      final name = t.getRect(find.byKey(const Key('Name')));
      expect(name.top, greaterThanOrEqualTo(rect.top));
      expect(name.bottom, lessThanOrEqualTo(rect.bottom));
    });
  }
}
