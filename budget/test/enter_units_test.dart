import 'package:budget/pages/investmentsPage.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets("units sheet focuses the field and checks the units held",
      (tester) async {
    appStateSettings = {
      ...await getDefaultPreferences(),
      "materialYou": false,
      "font": "Avenir",
    };
    double? selected;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => enterUnits(
            context,
            initialUnits: 0,
            allowZero: false,
            maxUnits: 10,
            onSelected: (units) => selected = units,
          ),
          child: Text("open"),
        ),
      ),
    ));
    await tester.tap(find.text("open"));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasFocus, isTrue);

    await tester.enterText(find.byType(EditableText), "11");
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(selected, isNull);
    expect(find.byType(EditableText), findsOneWidget);

    await tester.enterText(find.byType(EditableText), "9.5");
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(selected, 9.5);
  });
}
