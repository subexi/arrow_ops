import 'package:arrow_ops/features/incoming_invoice/domain/incoming_invoice_row.dart';
import 'package:arrow_ops/features/incoming_invoice/presentation/widgets/incoming_invoice_form_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Finder fieldByLabel(String label) {
    final labelFinder = find.text(label);
    expect(labelFinder, findsOneWidget);
    final decorator = find.ancestor(
      of: labelFinder,
      matching: find.byType(InputDecorator),
    );
    expect(decorator, findsOneWidget);
    final editable = find.descendant(
      of: decorator,
      matching: find.byType(EditableText),
    );
    expect(editable, findsOneWidget);
    return editable;
  }

  testWidgets('konvertiert datumseingabe beim verlassen auf JJJJ-MM-TT', (
    tester,
  ) async {
    IncomingInvoiceRow? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  result = await showDialog<IncomingInvoiceRow>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const IncomingInvoiceFormDialog(
                      nextId: 1,
                      nameOptions: ['Lieferant A'],
                      usageOptions: ['Verpackung'],
                      kat1Options: ['Kat1'],
                      kat2Options: ['Kat2'],
                      countryOptions: ['DE'],
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.enterText(fieldByLabel('Datum'), '01.12.2026');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    final dateField = tester.widget<EditableText>(fieldByLabel('Datum'));
    expect(dateField.controller.text, '2026-12-01');

    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.riDate, '2026-12-01');
  });

  testWidgets('setzt Kat2 beim Anlegen standardmäßig auf Bindestrich', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  await showDialog<IncomingInvoiceRow>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const IncomingInvoiceFormDialog(
                      nextId: 2,
                      nameOptions: ['Lieferant A'],
                      usageOptions: ['Verpackung'],
                      kat1Options: ['Kat1'],
                      kat2Options: ['Kat2 Alt'],
                      countryOptions: ['DE'],
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final kat2Dropdown = tester.widget<DropdownButtonFormField<String>>(
      find.widgetWithText(DropdownButtonFormField<String>, 'Kat2'),
    );
    expect(kat2Dropdown.initialValue, '-');
  });

  testWidgets('hält Bindestrich bei Kat2 auch später auswählbar', (
    tester,
  ) async {
    IncomingInvoiceRow? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  result = await showDialog<IncomingInvoiceRow>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const IncomingInvoiceFormDialog(
                      nextId: 3,
                      initialValue: IncomingInvoiceRow(
                        riId: 3,
                        riDate: '2026-12-01',
                        riName: 'Lieferant A',
                        riUsage: 'Verpackung',
                        riKat1: 'Kat1',
                        riKat2: 'Kat2 Alt',
                        riCountry: 'DE',
                      ),
                      nameOptions: ['Lieferant A'],
                      usageOptions: ['Verpackung'],
                      kat1Options: ['Kat1'],
                      kat2Options: ['Kat2 Alt'],
                      countryOptions: ['DE'],
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.tap(
      find.widgetWithText(DropdownButtonFormField<String>, 'Kat2'),
    );
    await tester.pumpAndSettle();
    expect(find.text('-'), findsWidgets);

    await tester.tap(find.text('-').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.riKat2, '-');
  });
}
