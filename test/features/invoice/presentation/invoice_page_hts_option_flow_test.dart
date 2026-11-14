import 'dart:io';

import 'package:arrow_ops/features/customer/data/customer_repository.dart';
import 'package:arrow_ops/features/customer/domain/country_tld.dart';
import 'package:arrow_ops/features/customer/domain/customer.dart';
import 'package:arrow_ops/features/invoice/data/invoice_document_build_service.dart';
import 'package:arrow_ops/features/invoice/data/invoice_pdf_service.dart';
import 'package:arrow_ops/features/invoice/presentation/invoice_page.dart';
import 'package:arrow_ops/features/order/data/order_repository.dart';
import 'package:arrow_ops/features/order/domain/invoice_models.dart';
import 'package:arrow_ops/features/order/domain/order_models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'shows HTS option only for invoice and keeps it disabled for packing list export',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final pdfService = _RecordingInvoicePdfService();

      await tester.pumpWidget(
        MaterialApp(
          home: InvoicePage(
            orderRepository: const _FakeOrderRepository(),
            customerRepository: const _FakeCustomerRepository(),
            documentBuilder: _FakeDocumentBuildService(),
            pdfService: pdfService,
            sharedPreferencesLoader:
                _throwingSharedPreferencesLoaderForWidgetTests,
            documentsDirectoryLoader: () async => Directory.current,
            exportTargetPathPicker:
                ({required fileName, required documentKind}) async =>
                    '/virtual/$fileName',
            pdfWriter:
                ({
                  required bytes,
                  required preferredPath,
                  required fileName,
                }) async => preferredPath,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final optionLabelFinder = find.text(
        'HTS-Code in Positionsbeschreibung anzeigen',
      );
      await _waitForFinder(tester, optionLabelFinder);
      expect(optionLabelFinder, findsOneWidget);
      await tester.ensureVisible(optionLabelFinder);
      await tester.pump();
      final optionTileFinder = find.byType(HtsCodeDescriptionOptionTile);
      expect(optionTileFinder, findsOneWidget);

      final exportButtonFinder = find.widgetWithText(
        FilledButton,
        'Rechnung exportieren',
      );
      await _waitForFinder(tester, exportButtonFinder);
      expect(exportButtonFinder, findsOneWidget);
      await _waitForEnabledExportButton(tester, exportButtonFinder);
      await tester.tap(exportButtonFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        pdfService.includeHtsCodeInDescriptionHistory,
        equals(<bool>[false]),
      );

      final optionTile = tester.widget<HtsCodeDescriptionOptionTile>(
        optionTileFinder,
      );
      optionTile.onChanged(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(exportButtonFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        pdfService.includeHtsCodeInDescriptionHistory,
        equals(<bool>[false, true]),
      );

      await _selectDocumentKind(tester, 'Lieferschein');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(optionLabelFinder, findsNothing);

      final packingListExportFinder = find.widgetWithText(
        FilledButton,
        'Lieferschein exportieren',
      );
      await _waitForFinder(tester, packingListExportFinder);
      await _waitForEnabledExportButton(tester, packingListExportFinder);
      await tester.tap(packingListExportFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        pdfService.includeHtsCodeInDescriptionHistory,
        equals(<bool>[false, true, false]),
      );

      await _selectDocumentKind(tester, 'Rechnung');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await _waitForFinder(tester, optionLabelFinder);
      final resetTile = tester.widget<HtsCodeDescriptionOptionTile>(
        find.byType(HtsCodeDescriptionOptionTile),
      );
      expect(resetTile.value, isFalse);
    },
  );
}

Future<SharedPreferences> _throwingSharedPreferencesLoaderForWidgetTests() {
  throw UnsupportedError(
    'SharedPreferences persistence is disabled in this test.',
  );
}

Future<void> _waitForFinder(WidgetTester tester, Finder finder) async {
  const maxIterations = 50;
  for (var i = 0; i < maxIterations; i++) {
    if (finder.evaluate().isNotEmpty) {
      return;
    }
    await tester.pump(const Duration(milliseconds: 200));
  }
  final texts = tester
      .widgetList<Text>(find.byType(Text))
      .map((widget) => widget.data)
      .whereType<String>()
      .where((value) => value.trim().isNotEmpty)
      .take(20)
      .toList(growable: false);
  fail(
    'Expected finder did not appear in time: $finder | visible texts: $texts',
  );
}

Future<void> _waitForEnabledExportButton(
  WidgetTester tester,
  Finder exportButtonFinder,
) async {
  const maxIterations = 30;
  for (var i = 0; i < maxIterations; i++) {
    final button = tester.widget<FilledButton>(exportButtonFinder);
    if (button.onPressed != null) {
      return;
    }
    await tester.pump(const Duration(milliseconds: 200));
  }
  fail('Export button did not become enabled in time.');
}

Future<void> _selectDocumentKind(WidgetTester tester, String label) async {
  final segmentFinder = find.widgetWithText(TextButton, label);
  if (segmentFinder.evaluate().isNotEmpty) {
    await tester.tap(segmentFinder.first);
    return;
  }
  await tester.tap(find.text(label).first);
}

class _RecordingInvoicePdfService extends InvoicePdfService {
  _RecordingInvoicePdfService();

  final List<bool> includeHtsCodeInDescriptionHistory = <bool>[];

  @override
  Future<List<int>> generatePdfBytes(
    InvoiceDocumentData data, {
    bool includeHtsCodeInDescription = false,
  }) async {
    includeHtsCodeInDescriptionHistory.add(includeHtsCodeInDescription);
    return <int>[37, 80, 68, 70];
  }

  @override
  String buildDefaultFileName(InvoiceDocumentData data) {
    return 'invoice-test.pdf';
  }
}

class _FakeOrderRepository extends OrderRepository {
  const _FakeOrderRepository();

  @override
  Future<List<OrderRow>> getOrders() async {
    return const <OrderRow>[
      OrderRow(
        oId: 'ORD-1',
        oCustomerId: 'C-1',
        oDate: '2026-11-12',
        oLanguage: 'EN',
      ),
    ];
  }
}

class _FakeCustomerRepository extends CustomerRepository {
  const _FakeCustomerRepository();

  @override
  Future<List<Customer>> getAll() async {
    return const <Customer>[
      Customer(
        cId: 'C-1',
        cLastName: 'Muster',
        cFirstName: 'Max',
        cStreetB: 'Main Street',
        cHouseNumberB: '1',
        cPostalCodeB: '12345',
        cCityB: 'Sampletown',
        cStreetD: 'Main Street',
        cHouseNumberD: '1',
        cPostalCodeD: '12345',
        cCityD: 'Sampletown',
        cCountryBId: 'DE',
        cCountryDId: 'DE',
      ),
    ];
  }

  @override
  Future<List<CountryTld>> getAllCountries() async {
    return const <CountryTld>[CountryTld(coTld: 'DE', coName: 'Germany')];
  }
}

class _FakeDocumentBuildService extends InvoiceDocumentBuildService {
  _FakeDocumentBuildService();

  @override
  Future<InvoiceDocumentData> buildFromOrder({
    required String orderId,
    InvoiceDocumentKind documentKind = InvoiceDocumentKind.invoice,
    bool isProforma = false,
    InvoiceSellerProfile sellerProfile = InvoiceSellerProfile.defaultProfile,
    String? invoiceNumber,
    String? invoiceDate,
    String? noteOverride,
  }) async {
    return InvoiceDocumentData(
      documentKind: documentKind,
      isProforma: isProforma,
      invoiceNumber: invoiceNumber ?? 'INV-1',
      invoiceDate: invoiceDate ?? '2026-11-12',
      orderDate: '2026-11-12',
      orderId: orderId,
      currency: 'EUR',
      language: 'EN',
      priceBasis: 'net',
      isReseller: false,
      isNoVatCustomer: false,
      seller: const InvoicePartyData(
        name: 'Seller',
        company: 'Seller GmbH',
        street: 'Seller Street',
        houseNumber: '1',
        postalCode: '11111',
        city: 'Seller City',
        countryCode: 'DE',
      ),
      buyer: const InvoicePartyData(
        name: 'Buyer',
        lastName: 'Muster',
        street: 'Buyer Street',
        houseNumber: '2',
        postalCode: '22222',
        city: 'Buyer City',
        countryCode: 'DE',
      ),
      delivery: const InvoicePartyData(
        name: 'Buyer',
        lastName: 'Muster',
        street: 'Buyer Street',
        houseNumber: '2',
        postalCode: '22222',
        city: 'Buyer City',
        countryCode: 'DE',
      ),
      footer: const InvoiceFooterData(),
      lines: const <InvoiceLineData>[
        InvoiceLineData(
          position: 1,
          articleId: 100,
          articleLabel: 'A-100',
          description: 'Item description',
          quantity: 1,
          unitPrice: 10,
          discountPercent: 0,
          lineTotal: 10,
          weightInGram: 100,
          hts: '1234.56.78',
        ),
      ],
      totals: const InvoiceTotalsData(
        itemsNet: 10,
        vatRate: 0,
        vatAmount: 0,
        itemsGross: 10,
        shipping: 0,
        paypalFee: 0,
        grandTotal: 10,
        totalWeightInGram: 100,
      ),
      note: noteOverride ?? '-',
      paymentLabel: '-',
      payDate: '',
      deliveryDate: '',
      trackingCode: '-',
    );
  }
}
