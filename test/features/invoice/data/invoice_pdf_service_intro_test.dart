import 'package:flutter_test/flutter_test.dart';

import 'package:arrow_ops/features/invoice/data/invoice_pdf_service.dart';
import 'package:arrow_ops/features/order/domain/invoice_models.dart';

void main() {
  group('InvoicePdfService.debugBuildIntroLines', () {
    const service = InvoicePdfService();

    test(
      'adds bold EN taxfree line above gratitude for reseller no-vat customer',
      () {
        final data = _documentData(
          language: 'EN',
          isReseller: true,
          isNoVatCustomer: true,
          buyerVatId: 'DE123456789',
        );

        final lines = service.debugBuildIntroLines(data, false);

        expect(lines, hasLength(2));
        expect(
          lines[0].text,
          'Taxfree intra-Community delivery VAT#: DE123456789',
        );
        expect(lines[0].bold, isTrue);
        expect(
          lines[1].text,
          'Thank you for your order. We charge as follows:',
        );
        expect(lines[1].bold, isTrue);
      },
    );

    test('does not add EN taxfree line when VAT-ID is missing', () {
      final data = _documentData(
        language: 'EN',
        isReseller: true,
        isNoVatCustomer: true,
        buyerVatId: '-',
      );

      final lines = service.debugBuildIntroLines(data, false);

      expect(lines, hasLength(1));
      expect(
        lines.single.text,
        'Thank you for your order. We charge as follows:',
      );
    });

    test('does not add EN taxfree line for packing list', () {
      final data = _documentData(
        language: 'EN',
        isReseller: true,
        isNoVatCustomer: true,
        buyerVatId: 'DE123456789',
        kind: InvoiceDocumentKind.packingList,
      );

      final lines = service.debugBuildIntroLines(data, false);

      expect(lines, isEmpty);
    });

    test('adds DE intra-community note before gratitude when VAT is zero', () {
      final data = _documentData(
        language: 'DE',
        isReseller: false,
        isNoVatCustomer: true,
        buyerVatId: 'DE123456789',
      );

      final lines = service.debugBuildIntroLines(data, true);

      expect(lines, hasLength(2));
      expect(
        lines[0].text,
        'Innergemeinschaftliche Lieferung, Ihre USt.-ID: DE123456789',
      );
      expect(lines[0].bold, isFalse);
      expect(
        lines[1].text,
        'Wir danken für Ihre Bestellung und berechnen wie folgt:',
      );
      expect(lines[1].bold, isTrue);
    });
  });

  group('InvoicePdfService.debugBuildLineHeaders', () {
    const service = InvoicePdfService();

    test('uses legacy DE headers for reseller invoice with VAT-ID', () {
      final data = _documentData(
        language: 'DE',
        isReseller: true,
        isNoVatCustomer: true,
        buyerVatId: 'DE123456789',
      );

      final headers = service.debugBuildLineHeaders(
        data: data,
        useGerman: true,
        showDiscountColumn: false,
      );

      expect(headers.contains('Einzelpreis'), isTrue);
      expect(headers.contains('Gesamtpreis'), isTrue);
      expect(headers.contains('Einzelpreis netto'), isFalse);
      expect(headers.contains('Gesamtpreis netto'), isFalse);
    });

    test('keeps DE netto headers for non-reseller net invoice', () {
      final data = _documentData(
        language: 'DE',
        isReseller: false,
        isNoVatCustomer: true,
        buyerVatId: 'DE123456789',
      );

      final headers = service.debugBuildLineHeaders(
        data: data,
        useGerman: true,
        showDiscountColumn: false,
      );

      expect(headers.contains('Einzelpreis'), isTrue);
      expect(headers.contains('Gesamtpreis'), isTrue);
      expect(headers.contains('Einzelpreis netto'), isFalse);
      expect(headers.contains('Gesamtpreis netto'), isFalse);
    });

    test(
      'marks net unit price as discount-inclusive when discount column is shown',
      () {
        final data = _documentData(
          language: 'EN',
          lines: const [
            InvoiceLineData(
              position: 1,
              articleId: 100,
              articleLabel: 'A-100',
              description: 'Item',
              quantity: 2,
              unitPrice: 9.9,
              discountPercent: 10,
              lineTotal: 19.8,
              weightInGram: 40,
            ),
          ],
        );

        final headers = service.debugBuildLineHeaders(
          data: data,
          useGerman: false,
          showDiscountColumn: true,
        );

        expect(headers.contains('Unit price (net, disc. incl.)'), isTrue);
      },
    );

    test('adds HTS header for packing list when delivery is outside EU', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.packingList,
        language: 'DE',
        delivery: const InvoicePartyData(name: 'Endkunde', countryCode: 'US'),
      );

      final headers = service.debugBuildLineHeaders(
        data: data,
        useGerman: true,
        showDiscountColumn: false,
      );

      expect(
        headers,
        equals(<String>[
          'Pos',
          'Artikel',
          'HTS-Code',
          'Einzelgewicht in g',
          'Gesamtgewicht in g',
          'Bezeichnung',
          'Menge',
        ]),
      );
    });

    test(
      'adds single and total weight headers for English non-EU packing list',
      () {
        final data = _documentData(
          kind: InvoiceDocumentKind.packingList,
          language: 'EN',
          delivery: const InvoicePartyData(
            name: 'End Customer',
            countryCode: 'US',
          ),
        );

        final headers = service.debugBuildLineHeaders(
          data: data,
          useGerman: false,
          showDiscountColumn: false,
        );

        expect(
          headers,
          equals(<String>[
            'Pos.',
            'ID',
            'HTS code',
            'Single weight in g',
            'Total weight in g',
            'Description',
            'Qty',
          ]),
        );
      },
    );

    test(
      'does not add HTS header for packing list when delivery is inside EU',
      () {
        final data = _documentData(
          kind: InvoiceDocumentKind.packingList,
          language: 'DE',
          delivery: const InvoicePartyData(name: 'Endkunde', countryCode: 'DE'),
        );

        final headers = service.debugBuildLineHeaders(
          data: data,
          useGerman: true,
          showDiscountColumn: false,
        );

        expect(
          headers,
          equals(<String>['Pos', 'Artikel', 'Bezeichnung', 'Menge']),
        );
      },
    );
  });

  group('InvoicePdfService.debugBuildLineDescription', () {
    const service = InvoicePdfService();

    test('prepends HTS-Code line for German documents when enabled', () {
      const line = InvoiceLineData(
        position: 1,
        articleId: 100,
        articleLabel: 'A-100',
        description: 'Artikelbeschreibung',
        quantity: 1,
        unitPrice: 10,
        discountPercent: 0,
        lineTotal: 10,
        weightInGram: 50,
        hts: '8471.80.00',
      );

      final text = service.debugBuildLineDescription(
        line: line,
        useGerman: true,
        isPackingList: false,
        includeHtsCodeInDescription: true,
      );

      expect(text, equals('HTS-Code: 8471.80.00\nArtikelbeschreibung'));
    });

    test('prepends HTS Code line for English documents when enabled', () {
      const line = InvoiceLineData(
        position: 1,
        articleId: 100,
        articleLabel: 'A-100',
        description: 'Item description',
        quantity: 1,
        unitPrice: 10,
        discountPercent: 0,
        lineTotal: 10,
        weightInGram: 50,
        hts: '8471.80.00',
      );

      final text = service.debugBuildLineDescription(
        line: line,
        useGerman: false,
        isPackingList: false,
        includeHtsCodeInDescription: true,
      );

      expect(text, equals('HTS Code: 8471.80.00\nItem description'));
    });

    test('keeps original description when HTS option is disabled', () {
      const line = InvoiceLineData(
        position: 1,
        articleId: 100,
        articleLabel: 'A-100',
        description: 'Item description',
        quantity: 1,
        unitPrice: 10,
        discountPercent: 0,
        lineTotal: 10,
        weightInGram: 50,
        hts: '8471.80.00',
      );

      final text = service.debugBuildLineDescription(
        line: line,
        useGerman: false,
        isPackingList: false,
        includeHtsCodeInDescription: false,
      );

      expect(text, equals('Item description'));
    });
  });

  group('InvoicePdfService.debugBuildInvoiceHeadlineLabel', () {
    const service = InvoicePdfService();

    test(
      'uses Proforma Rechnung label for DE invoice when proforma is enabled',
      () {
        final data = _documentData(
          language: 'DE',
          kind: InvoiceDocumentKind.invoice,
          isProforma: true,
        );

        final label = service.debugBuildInvoiceHeadlineLabel(data, true);

        expect(label, equals('Bestellung / Proforma Rechnung-Nr.'));
      },
    );

    test(
      'uses Proforma invoice label for EN invoice when proforma is enabled',
      () {
        final data = _documentData(
          language: 'EN',
          kind: InvoiceDocumentKind.invoice,
          isProforma: true,
        );

        final label = service.debugBuildInvoiceHeadlineLabel(data, false);

        expect(label, equals('Order / Proforma invoice no.'));
      },
    );
  });

  group('InvoicePdfService.debugBuildPackingListMetaLines', () {
    const service = InvoicePdfService();

    test('shows alphanumeric tracking code in packing list meta', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.packingList,
        note: '-',
      ).copyWithTrackingCode('AB12CD34EF56');

      final lines = service.debugBuildPackingListMetaLines(data, true);

      expect(lines, contains('Trackingcode: AB12CD34EF56'));
    });

    test('cuts prefix up to first whitespace for tracking code', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.packingList,
        note: '-',
      ).copyWithTrackingCode('DHL AB12CD34EF56');

      final lines = service.debugBuildPackingListMetaLines(data, true);

      expect(lines, contains('Trackingcode: AB12CD34EF56'));
    });

    test('keeps packing list meta order as weight, note, tracking', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.packingList,
        note: 'Bitte beim Nachbarn klingeln',
      ).copyWithTrackingCode('123456789');

      final lines = service.debugBuildPackingListMetaLines(data, true);

      expect(lines, hasLength(3));
      expect(lines[0].startsWith('Warengewicht:'), isTrue);
      expect(lines[1], equals('Lieferhinweis: Bitte beim Nachbarn klingeln'));
      expect(lines[2], equals('Trackingcode: 123456789'));
    });

    test('includes delivery note and tracking in German packing list meta', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.packingList,
        note: 'Bitte beim Nachbarn klingeln',
      ).copyWithTrackingCode('123456789');

      final lines = service.debugBuildPackingListMetaLines(data, true);

      expect(lines, contains('Lieferhinweis: Bitte beim Nachbarn klingeln'));
      expect(lines, contains('Trackingcode: 123456789'));
    });

    test('omits delivery note line when note is empty placeholder', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.packingList,
        note: '-',
      );

      final lines = service.debugBuildPackingListMetaLines(data, true);

      expect(lines.where((line) => line.startsWith('Lieferhinweis:')), isEmpty);
    });
  });

  group('InvoicePdfService.generatePdfBytes', () {
    const service = InvoicePdfService();

    test('creates invoice PDF when grand total is zero', () async {
      final data = _documentData(
        kind: InvoiceDocumentKind.invoice,
        totals: const InvoiceTotalsData(
          itemsNet: 0,
          vatRate: 0,
          vatAmount: 0,
          itemsGross: 0,
          shipping: 0,
          paypalFee: 0,
          grandTotal: 0,
          totalWeightInGram: 0,
        ),
        lines: const <InvoiceLineData>[],
      );

      final bytes = await service.generatePdfBytes(data);

      expect(bytes, isNotEmpty);
    });

    test('creates packing list PDF when grand total is zero', () async {
      final data = _documentData(
        kind: InvoiceDocumentKind.packingList,
        totals: const InvoiceTotalsData(
          itemsNet: 0,
          vatRate: 0,
          vatAmount: 0,
          itemsGross: 0,
          shipping: 0,
          paypalFee: 0,
          grandTotal: 0,
          totalWeightInGram: 0,
        ),
        lines: const <InvoiceLineData>[],
      );

      final bytes = await service.generatePdfBytes(data);

      expect(bytes, isNotEmpty);
    });

    test(
      'creates non-EU packing list PDF with HTS column and item rows',
      () async {
        final data = _documentData(
          kind: InvoiceDocumentKind.packingList,
          delivery: const InvoicePartyData(
            name: 'John Doe',
            street: 'Dock Road',
            houseNumber: '7',
            postalCode: '90210',
            city: 'Los Angeles',
            countryCode: 'US',
          ),
          totals: const InvoiceTotalsData(
            itemsNet: 0,
            vatRate: 0,
            vatAmount: 0,
            itemsGross: 0,
            shipping: 0,
            paypalFee: 0,
            grandTotal: 0,
            totalWeightInGram: 120,
          ),
          lines: const <InvoiceLineData>[
            InvoiceLineData(
              position: 1,
              articleId: 100,
              articleLabel: 'A-100',
              description: 'Test item',
              quantity: 1,
              unitPrice: 0,
              discountPercent: 0,
              lineTotal: 0,
              weightInGram: 120,
              hts: '1234.56.78',
            ),
          ],
        );

        final bytes = await service.generatePdfBytes(data);

        expect(bytes, isNotEmpty);
      },
    );
  });

  group('InvoicePdfService proforma shipping/payment behavior', () {
    const service = InvoicePdfService();

    test(
      'removes shipping and paypal fee from displayed totals for proforma invoice',
      () {
        final data = _documentData(
          kind: InvoiceDocumentKind.invoice,
          isProforma: true,
        );

        final displayTotals = service.debugDisplayTotals(data);

        expect(displayTotals.shipping, 0);
        expect(displayTotals.paypalFee, 0);
        expect(displayTotals.grandTotal, 100);
      },
    );

    test('hides payment label when proforma invoice uses PayPal', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.invoice,
        isProforma: true,
        paymentLabel: 'PayPal',
      );

      expect(service.debugShouldShowPaymentLabel(data), isFalse);
    });

    test('shows separate VAT row for German net invoice with VAT rate', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.invoice,
        language: 'DE',
        totals: const InvoiceTotalsData(
          itemsNet: 100,
          vatRate: 19,
          vatAmount: 19,
          itemsGross: 119,
          shipping: 0,
          paypalFee: 0,
          grandTotal: 119,
          totalWeightInGram: 0,
        ),
      );

      expect(service.debugShouldShowGermanSeparateVat(data), isTrue);
    });

    test('does not show separate VAT row for German gross invoice', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.invoice,
        language: 'DE',
        totals: const InvoiceTotalsData(
          itemsNet: 100,
          vatRate: 19,
          vatAmount: 19,
          itemsGross: 119,
          shipping: 0,
          paypalFee: 0,
          grandTotal: 119,
          totalWeightInGram: 0,
        ),
      );

      final grossData = data.copyWithPriceBasis('gross');

      expect(service.debugShouldShowGermanSeparateVat(grossData), isFalse);
    });

    test('hides German VAT hint when VAT is shown as separate totals row', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.invoice,
        language: 'DE',
        totals: const InvoiceTotalsData(
          itemsNet: 100,
          vatRate: 19,
          vatAmount: 19,
          itemsGross: 119,
          shipping: 0,
          paypalFee: 0,
          grandTotal: 119,
          totalWeightInGram: 0,
        ),
      );

      expect(service.debugShouldShowGermanSeparateVat(data), isTrue);
      expect(service.debugShouldShowVatHint(data), isFalse);
    });

    test('keeps German VAT hint for gross invoices', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.invoice,
        language: 'DE',
        totals: const InvoiceTotalsData(
          itemsNet: 100,
          vatRate: 19,
          vatAmount: 19,
          itemsGross: 119,
          shipping: 0,
          paypalFee: 0,
          grandTotal: 119,
          totalWeightInGram: 0,
        ),
      ).copyWithPriceBasis('gross');

      expect(service.debugShouldShowGermanSeparateVat(data), isFalse);
      expect(service.debugShouldShowVatHint(data), isTrue);
    });
  });

  group('InvoicePdfService US address formatting for proforma', () {
    const service = InvoicePdfService();

    test(
      'reduces state token to abbreviation and avoids duplication in proforma',
      () {
        const party = InvoicePartyData(
          name: 'Recipient',
          city: 'Ashley, IN',
          state: 'IN-Indiana',
          postalCode: '46705',
          countryCode: 'US',
        );

        final line = service.debugPostalCityLine(
          party,
          useGerman: false,
          isProforma: true,
        );

        expect(line, equals('Ashley, IN 46705'));
      },
    );

    test('applies state deduplication also when proforma is disabled', () {
      const party = InvoicePartyData(
        name: 'Recipient',
        city: 'Ashley, IN',
        state: 'IN-Indiana',
        postalCode: '46705',
        countryCode: 'US',
      );

      final line = service.debugPostalCityLine(
        party,
        useGerman: false,
        isProforma: false,
      );

      expect(line, equals('Ashley, IN 46705'));
    });

    test(
      'places house number before street for US addresses in German layout',
      () {
        const party = InvoicePartyData(
          name: 'Recipient',
          street: 'Main Street',
          houseNumber: '42',
          countryCode: 'US',
        );

        final line = service.debugStreetAddressLine(party, useGerman: true);

        expect(line, equals('42 Main Street'));
      },
    );

    test(
      'places house number before street for US addresses in English layout',
      () {
        const party = InvoicePartyData(
          name: 'Recipient',
          street: 'Main Street',
          houseNumber: '42',
          countryCode: 'US',
        );

        final line = service.debugStreetAddressLine(party, useGerman: false);

        expect(line, equals('42 Main Street'));
      },
    );

    test('places house number before street for France in German layout', () {
      const party = InvoicePartyData(
        name: 'Recipient',
        street: 'Rue de Rivoli',
        houseNumber: '10',
        countryCode: 'Frankreich',
      );

      final line = service.debugStreetAddressLine(party, useGerman: true);

      expect(line, equals('10 Rue de Rivoli'));
    });

    test('places house number before street for France in English layout', () {
      const party = InvoicePartyData(
        name: 'Recipient',
        street: 'Rue de Rivoli',
        houseNumber: '10',
        countryCode: 'France',
      );

      final line = service.debugStreetAddressLine(party, useGerman: false);

      expect(line, equals('10 Rue de Rivoli'));
    });
  });

  group('InvoicePdfService Italy address formatting', () {
    const service = InvoicePdfService();

    test('formats city with province abbreviation in parentheses', () {
      const party = InvoicePartyData(
        name: 'Recipient',
        city: 'Parma',
        state: 'PR-Parma',
        postalCode: '43121',
        countryCode: 'IT',
      );

      final line = service.debugPostalCityLine(party, useGerman: true);

      expect(line, equals('43121 Parma (PR)'));
    });

    test(
      'does not duplicate province when city already contains abbreviation',
      () {
        const party = InvoicePartyData(
          name: 'Recipient',
          city: 'Parma (PR)',
          state: 'PR-Parma',
          postalCode: '43121',
          countryCode: 'IT',
        );

        final line = service.debugPostalCityLine(party, useGerman: true);

        expect(line, equals('43121 Parma (PR)'));
      },
    );

    test('applies same formatting for packing list delivery recipient', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.packingList,
        buyer: const InvoicePartyData(
          name: 'Buyer',
          street: 'Main Street',
          houseNumber: '1',
          postalCode: '11111',
          city: 'Stuttgart',
          countryCode: 'DE',
        ),
        delivery: const InvoicePartyData(
          name: 'Recipient',
          street: 'Via Roma',
          houseNumber: '10',
          postalCode: '43121',
          city: 'Parma',
          state: 'PR-Parma',
          countryCode: 'IT',
        ),
      );

      final line = service.debugPostalCityLine(data.delivery, useGerman: true);

      expect(line, equals('43121 Parma (PR)'));
    });
  });

  group('InvoicePdfService.buildDefaultFileName', () {
    const service = InvoicePdfService();

    test('strips special characters from last name token', () {
      final data = _documentData(lastName: 'Muller/Jager-Muller-Muller');

      final fileName = service.buildDefaultFileName(data);

      expect(fileName, equals('1001_Muller_Jager-Muller-Muller_in.pdf'));
    });

    test('transliterates diacritics in last name token', () {
      final data = _documentData(lastName: 'ŽELEZNIK');

      final fileName = service.buildDefaultFileName(data);

      expect(fileName, equals('1001_ZELEZNIK_in.pdf'));
    });

    test('falls back to Unbekannt when last name has no usable token', () {
      final data = _documentData(lastName: '***');

      final fileName = service.buildDefaultFileName(data);

      expect(fileName, equals('1001_Unbekannt_in.pdf'));
    });

    test(
      'adds end-customer last name for packing list when delivery differs',
      () {
        final data = _documentData(
          kind: InvoiceDocumentKind.packingList,
          lastName: 'Mueller',
          delivery: const InvoicePartyData(
            name: 'Anna Schmidt',
            street: 'Lieferweg',
            houseNumber: '7',
            postalCode: '12345',
            city: 'Berlin',
            countryCode: 'DE',
          ),
        );

        final fileName = service.buildDefaultFileName(data);

        expect(fileName, equals('1001_Mueller_Schmidt_pl.pdf'));
      },
    );

    test(
      'picks surname from "Surname, Firstname" comma-separated delivery name',
      () {
        final data = _documentData(
          lastName: 'BAUMANN',
          delivery: const InvoicePartyData(
            name: 'Weinfurtner, Peter',
            street: 'Lieferweg',
            houseNumber: '7',
            postalCode: '12345',
            city: 'Berlin',
            countryCode: 'DE',
          ),
        );

        final fileName = service.buildDefaultFileName(data);

        expect(fileName, equals('1001_BAUMANN_Weinfurtner_in.pdf'));
      },
    );

    test(
      'picks first ALL-CAPS token as surname when delivery name is "SURNAME Firstname" format',
      () {
        final data = _documentData(
          lastName: 'BAUMANN',
          delivery: const InvoicePartyData(
            name: 'WEINFURTER Peter',
            street: 'Lieferweg',
            houseNumber: '7',
            postalCode: '12345',
            city: 'Berlin',
            countryCode: 'DE',
          ),
        );

        final fileName = service.buildDefaultFileName(data);

        expect(fileName, equals('1001_BAUMANN_WEINFURTER_in.pdf'));
      },
    );

    test(
      'keeps previous packing list filename when delivery equals billing',
      () {
        const sameParty = InvoicePartyData(
          name: 'Buyer',
          lastName: 'Mueller',
          street: 'Main Street',
          houseNumber: '1',
          postalCode: '11111',
          city: 'Stuttgart',
          countryCode: 'DE',
        );
        final data = _documentData(
          kind: InvoiceDocumentKind.packingList,
          lastName: 'Mueller',
          buyer: sameParty,
          delivery: sameParty,
        );

        final fileName = service.buildDefaultFileName(data);

        expect(fileName, equals('1001_Mueller_pl.pdf'));
      },
    );

    test(
      'does not append end-customer token when only recipient name differs',
      () {
        final data = _documentData(
          kind: InvoiceDocumentKind.packingList,
          lastName: 'Mueller',
          buyer: const InvoicePartyData(
            name: 'Buyer Name',
            lastName: 'Mueller',
            company: 'Arrow GmbH',
            street: 'Main Street',
            houseNumber: '1',
            postalCode: '11111',
            city: 'Stuttgart',
            countryCode: 'DE',
          ),
          delivery: const InvoicePartyData(
            name: 'Endkunde Name',
            street: 'Main Street',
            houseNumber: '1',
            postalCode: '11111',
            city: 'Stuttgart',
            countryCode: 'DE',
          ),
        );

        final fileName = service.buildDefaultFileName(data);

        expect(fileName, equals('1001_Mueller_pl.pdf'));
      },
    );

    test('keeps packing list filename bounded for very long delivery names', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.packingList,
        lastName: 'Mueller',
        buyer: const InvoicePartyData(
          name: 'Buyer Name',
          lastName: 'Mueller',
          street: 'Main Street',
          houseNumber: '1',
          postalCode: '11111',
          city: 'Stuttgart',
          countryCode: 'DE',
        ),
        delivery: const InvoicePartyData(
          name:
              'AReallyReallyReallyReallyReallyReallyReallyReallyReallyReallyLongDeliverySurnameTokenWithExtraWords',
          street: 'Lieferweg',
          houseNumber: '7',
          postalCode: '12345',
          city: 'Berlin',
          countryCode: 'US',
        ),
      );

      final fileName = service.buildDefaultFileName(data);

      expect(fileName.endsWith('.pdf'), isTrue);
      expect(fileName.length <= 120, isTrue);
      expect(fileName.contains('_pl.pdf'), isTrue);
    });
  });

  group('InvoicePdfService delivery address rubric visibility', () {
    const service = InvoicePdfService();

    test('hides rubric for packing list when delivery differs', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.packingList,
        buyer: const InvoicePartyData(
          name: 'Buyer',
          street: 'Main Street',
          houseNumber: '1',
          postalCode: '11111',
          city: 'Stuttgart',
          countryCode: 'DE',
        ),
        delivery: const InvoicePartyData(
          name: 'Delivery',
          street: 'Lieferweg',
          houseNumber: '7',
          postalCode: '12345',
          city: 'Berlin',
          countryCode: 'DE',
        ),
      );

      expect(service.debugShouldShowDeliveryAddressRubric(data), isFalse);
    });

    test('hides rubric for packing list when delivery equals billing', () {
      const sameAddress = InvoicePartyData(
        name: 'Buyer',
        street: 'Main Street',
        houseNumber: '1',
        postalCode: '11111',
        city: 'Stuttgart',
        countryCode: 'DE',
      );
      final data = _documentData(
        kind: InvoiceDocumentKind.packingList,
        buyer: sameAddress,
        delivery: sameAddress,
      );

      expect(service.debugShouldShowDeliveryAddressRubric(data), isFalse);
    });

    test('hides rubric when only recipient name differs', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.packingList,
        buyer: const InvoicePartyData(
          name: 'Buyer Name',
          street: 'Main Street',
          houseNumber: '1',
          postalCode: '11111',
          city: 'Stuttgart',
          countryCode: 'DE',
        ),
        delivery: const InvoicePartyData(
          name: 'Endkunde Name',
          street: 'Main Street',
          houseNumber: '1',
          postalCode: '11111',
          city: 'Stuttgart',
          countryCode: 'DE',
        ),
      );

      expect(service.debugShouldShowDeliveryAddressRubric(data), isFalse);
    });

    test(
      'uses buyer address block for packing list when addresses are equal',
      () {
        const buyer = InvoicePartyData(
          name: 'Buyer Name',
          company: 'Arrow GmbH',
          street: 'Main Street',
          houseNumber: '1',
          postalCode: '11111',
          city: 'Stuttgart',
          countryCode: 'DE',
        );
        const delivery = InvoicePartyData(
          name: 'Endkunde Name',
          street: 'Main Street',
          houseNumber: '1',
          postalCode: '11111',
          city: 'Stuttgart',
          countryCode: 'DE',
        );
        final data = _documentData(
          kind: InvoiceDocumentKind.packingList,
          buyer: buyer,
          delivery: delivery,
        );

        expect(service.debugUsesBuyerForShippingRubric(data), isTrue);
      },
    );

    test(
      'uses delivery address block for packing list when addresses differ',
      () {
        final data = _documentData(
          kind: InvoiceDocumentKind.packingList,
          buyer: const InvoicePartyData(
            name: 'Buyer Name',
            company: 'Arrow GmbH',
            street: 'Main Street',
            houseNumber: '1',
            postalCode: '11111',
            city: 'Stuttgart',
            countryCode: 'DE',
          ),
          delivery: const InvoicePartyData(
            name: 'Endkunde Name',
            street: 'Lieferweg',
            houseNumber: '7',
            postalCode: '12345',
            city: 'Berlin',
            countryCode: 'DE',
          ),
        );

        expect(service.debugUsesBuyerForShippingRubric(data), isFalse);
      },
    );

    test('uses buyer address block for invoice when addresses are equal', () {
      const buyer = InvoicePartyData(
        name: 'Buyer Name',
        company: 'Arrow GmbH',
        street: 'Main Street',
        houseNumber: '1',
        postalCode: '11111',
        city: 'Stuttgart',
        countryCode: 'DE',
      );
      const delivery = InvoicePartyData(
        name: 'Endkunde Name',
        street: 'Main Street',
        houseNumber: '1',
        postalCode: '11111',
        city: 'Stuttgart',
        countryCode: 'DE',
      );
      final data = _documentData(
        kind: InvoiceDocumentKind.invoice,
        buyer: buyer,
        delivery: delivery,
      );

      expect(service.debugUsesBuyerForShippingRubric(data), isTrue);
    });

    test('uses delivery address block for invoice when addresses differ', () {
      final data = _documentData(
        kind: InvoiceDocumentKind.invoice,
        buyer: const InvoicePartyData(
          name: 'Buyer Name',
          company: 'Arrow GmbH',
          street: 'Main Street',
          houseNumber: '1',
          postalCode: '11111',
          city: 'Stuttgart',
          countryCode: 'DE',
        ),
        delivery: const InvoicePartyData(
          name: 'Endkunde Name',
          street: 'Lieferweg',
          houseNumber: '7',
          postalCode: '12345',
          city: 'Berlin',
          countryCode: 'DE',
        ),
      );

      expect(service.debugUsesBuyerForShippingRubric(data), isFalse);
    });
  });

  group('InvoicePdfService.debugFormatAddressDisplayName', () {
    const service = InvoicePdfService();

    test('formats "Firstname Surname" as "Firstname SURNAME"', () {
      final text = service.debugFormatAddressDisplayName('Anna Schmidt');

      expect(text, equals('Anna SCHMIDT'));
    });

    test('formats "Surname, Firstname" as "Firstname SURNAME"', () {
      final text = service.debugFormatAddressDisplayName('Schmidt, Anna');

      expect(text, equals('Anna SCHMIDT'));
    });

    test('formats "SURNAME Firstname" as "Firstname SURNAME"', () {
      final text = service.debugFormatAddressDisplayName('SCHMIDT Anna');

      expect(text, equals('Anna SCHMIDT'));
    });

    test('formats single token names as uppercase', () {
      final text = service.debugFormatAddressDisplayName('Schmidt');

      expect(text, equals('SCHMIDT'));
    });
  });

  group('InvoicePdfService.debugDisplayCountryForAddress', () {
    const service = InvoicePdfService();

    test('hides Germany by default', () {
      final text = service.debugDisplayCountryForAddress('DE');

      expect(text, equals(''));
    });

    test('shows mapped country when address is not Germany', () {
      final text = service.debugDisplayCountryForAddress('IT');

      expect(text, equals('Italy'));
    });

    test('shows full country name for ISO-3 abbreviations', () {
      final text = service.debugDisplayCountryForAddress('FRA');

      expect(text, equals('France'));
    });

    test('shows mapped country name for Slovakia token', () {
      final text = service.debugDisplayCountryForAddress('SK');

      expect(text, equals('Slovakia'));
    });

    test('shows Germany only when explicitly requested', () {
      final text = service.debugDisplayCountryForAddress(
        'Germany',
        showGermany: true,
      );

      expect(text, equals('Germany'));
    });
  });

  group('InvoicePdfService.debugSanitizePdfText', () {
    const service = InvoicePdfService();

    test(
      'converts escaped newline sequences to real line breaks when enabled',
      () {
        final text = service.debugSanitizePdfText(
          'Zeile 1\\nZeile 2',
          preserveLineBreaks: true,
        );

        expect(text, equals('Zeile 1\nZeile 2'));
      },
    );

    test('flattens line breaks to spaces in normal text mode', () {
      final text = service.debugSanitizePdfText('Zeile 1\\nZeile 2');

      expect(text, equals('Zeile 1 Zeile 2'));
    });

    test('converts visible return symbols to real line breaks', () {
      final text = service.debugSanitizePdfText(
        'Zeile 1↵Zeile 2⏎Zeile 3',
        preserveLineBreaks: true,
      );

      expect(text, equals('Zeile 1\nZeile 2\nZeile 3'));
    });

    test('keeps bullet character instead of replacing it with star', () {
      final text = service.debugSanitizePdfText('• Punkt A');

      expect(text, equals('• Punkt A'));
    });
  });
}

InvoiceDocumentData _documentData({
  String language = 'EN',
  bool isReseller = false,
  bool isNoVatCustomer = false,
  bool isProforma = false,
  String paymentLabel = '-',
  String note = '-',
  String buyerVatId = '-',
  String lastName = 'BuyerLastName',
  InvoiceDocumentKind kind = InvoiceDocumentKind.invoice,
  InvoicePartyData? buyer,
  InvoicePartyData? delivery,
  List<InvoiceLineData>? lines,
  InvoiceTotalsData? totals,
}) {
  final effectiveBuyer =
      buyer ??
      InvoicePartyData(name: 'Buyer', lastName: lastName, vatId: buyerVatId);

  return InvoiceDocumentData(
    documentKind: kind,
    isProforma: isProforma,
    invoiceNumber: 'INV-1',
    invoiceDate: '2026-06-20',
    orderDate: '2026-06-19',
    orderId: '1001',
    currency: 'EUR',
    language: language,
    priceBasis: 'net',
    isReseller: isReseller,
    isNoVatCustomer: isNoVatCustomer,
    seller: const InvoicePartyData(name: 'Seller'),
    buyer: effectiveBuyer,
    delivery: delivery ?? const InvoicePartyData(name: 'Delivery'),
    footer: const InvoiceFooterData(),
    lines: lines ?? const <InvoiceLineData>[],
    totals:
        totals ??
        const InvoiceTotalsData(
          itemsNet: 100,
          vatRate: 0,
          vatAmount: 0,
          itemsGross: 100,
          shipping: 20,
          paypalFee: 5,
          grandTotal: 125,
          totalWeightInGram: 0,
        ),
    note: note,
    paymentLabel: paymentLabel,
  );
}

extension on InvoiceDocumentData {
  InvoiceDocumentData copyWithPriceBasis(String nextPriceBasis) {
    return InvoiceDocumentData(
      documentKind: documentKind,
      isProforma: isProforma,
      invoiceNumber: invoiceNumber,
      invoiceDate: invoiceDate,
      orderDate: orderDate,
      orderId: orderId,
      currency: currency,
      language: language,
      priceBasis: nextPriceBasis,
      isReseller: isReseller,
      isNoVatCustomer: isNoVatCustomer,
      seller: seller,
      buyer: buyer,
      delivery: delivery,
      footer: footer,
      lines: lines,
      totals: totals,
      note: note,
      paymentLabel: paymentLabel,
      payDate: payDate,
      deliveryDate: deliveryDate,
      trackingCode: trackingCode,
    );
  }

  InvoiceDocumentData copyWithTrackingCode(String trackingCode) {
    return InvoiceDocumentData(
      documentKind: documentKind,
      isProforma: isProforma,
      invoiceNumber: invoiceNumber,
      invoiceDate: invoiceDate,
      orderDate: orderDate,
      orderId: orderId,
      currency: currency,
      language: language,
      priceBasis: priceBasis,
      isReseller: isReseller,
      isNoVatCustomer: isNoVatCustomer,
      seller: seller,
      buyer: buyer,
      delivery: delivery,
      footer: footer,
      lines: lines,
      totals: totals,
      note: note,
      paymentLabel: paymentLabel,
      payDate: payDate,
      deliveryDate: deliveryDate,
      trackingCode: trackingCode,
    );
  }
}
