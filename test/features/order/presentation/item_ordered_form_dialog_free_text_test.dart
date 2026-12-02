import 'package:arrow_ops/features/item/domain/item_models.dart';
import 'package:arrow_ops/features/order/domain/order_models.dart';
import 'package:arrow_ops/features/order/presentation/widgets/item_ordered_form_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<ItemOrderedRow?> openDialogAndSaveFreeText(
    WidgetTester tester, {
    required List<ItemCatalogueRow> catalogueItems,
  }) async {
    ItemOrderedRow? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  result = await showDialog<ItemOrderedRow>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => ItemOrderedFormDialog(
                      orderId: '2512302119',
                      orderLanguage: 'DE',
                      orderPriceBasis: 'net',
                      isDealerCustomer: false,
                      availableItems: catalogueItems,
                      initialPos: 1,
                      initialValue: const ItemOrderedRow(
                        ioOrderId: '2512302119',
                        ioPos: 1,
                        ioItemId: 0,
                        ioIdi: '',
                      ),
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

    await tester.enterText(
      fieldByLabel('Freitext-Bezeichnung'),
      'Sonderanfertigung',
    );
    await tester.enterText(
      fieldByLabel('Beschreibung'),
      'Individuelle Position nur fuer diesen Auftrag',
    );
    await tester.enterText(fieldByLabel('Einzelpreis'), '42,50');

    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    return result;
  }

  testWidgets('speichert freitextposition ohne katalogartikel', (tester) async {
    final result = await openDialogAndSaveFreeText(
      tester,
      catalogueItems: const [
        ItemCatalogueRow(
          icId: 1,
          icIdi: 'ART-001',
          icDescriptionDeLong: 'Artikel eins',
        ),
      ],
    );

    expect(result, isNotNull);
    expect(result!.ioItemId, 0);
    expect(result.ioIdi, 'Sonderanfertigung');
    expect(
      result.ioDescriptionDeLong,
      'Individuelle Position nur fuer diesen Auftrag',
    );
    expect(result.ioUnitPrice, 42.5);
  });

  testWidgets(
    'startet bei neuer position mit artikelauswahl und optionalem freitext',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () async {
                    await showDialog<ItemOrderedRow>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => const ItemOrderedFormDialog(
                        orderId: '2512302119',
                        orderLanguage: 'DE',
                        orderPriceBasis: 'net',
                        isDealerCustomer: false,
                        availableItems: [
                          ItemCatalogueRow(
                            icId: 1,
                            icIdi: 'ART-001',
                            icDescriptionDeLong: 'Artikel eins',
                          ),
                        ],
                        initialPos: 1,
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

      expect(find.text('Freitext-Bezeichnung'), findsNothing);
      expect(find.byType(DropdownMenu<int>), findsWidgets);
      expect(find.text('Bitte einen Artikel auswählen.'), findsOneWidget);
    },
  );
}
