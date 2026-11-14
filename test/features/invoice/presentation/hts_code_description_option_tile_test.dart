import 'package:arrow_ops/features/invoice/presentation/invoice_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('zeigt HTS-Code Option mit Texten an', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HtsCodeDescriptionOptionTile(value: false, onChanged: (_) {}),
        ),
      ),
    );

    expect(find.byType(CheckboxListTile), findsOneWidget);
    expect(
      find.text('HTS-Code in Positionsbeschreibung anzeigen'),
      findsOneWidget,
    );
    expect(
      find.text('Erste Zeile pro Position: "HTS-Code: ..." / "HTS Code: ..."'),
      findsOneWidget,
    );
  });

  testWidgets('ruft onChanged mit neuem Wert auf', (tester) async {
    bool? changedValue;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return HtsCodeDescriptionOptionTile(
                value: changedValue ?? false,
                onChanged: (value) {
                  changedValue = value;
                  setState(() {});
                },
              );
            },
          ),
        ),
      ),
    );

    expect(changedValue, isNull);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();

    expect(changedValue, isTrue);
  });
}
