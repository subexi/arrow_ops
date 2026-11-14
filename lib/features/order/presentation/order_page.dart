import 'dart:io';
import 'dart:typed_data';

import 'package:data_table_2/data_table_2.dart';
import 'package:file_picker/file_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' show DataCell, DataRow;
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as flutter_material show Material, MaterialType;
import 'package:material_ui/material_ui.dart' hide DataCell, DataColumn, DataRow;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../customer/data/customer_repository.dart';
import '../../item/data/item_image_storage_service.dart';
import '../../customer/domain/customer.dart';
import '../../customer/domain/country_tld.dart';
import '../../customer/presentation/customer_page.dart';
import '../../item/domain/item_models.dart';
import '../data/invoice_calculation_service.dart';
import '../data/order_repository.dart';
import '../domain/order_models.dart';
import 'widgets/item_ordered_form_dialog.dart';
import 'widgets/order_form_dialog.dart';

class HtsCodeCellContent extends StatelessWidget {
  const HtsCodeCellContent({
    super.key,
    required this.code,
    required this.onOpen,
    this.onDoubleTap,
  });

  final String code;
  final VoidCallback onOpen;
  final VoidCallback? onDoubleTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTap: onDoubleTap,
      child: Row(
        children: [
          Expanded(
            child: SelectableText(
              code,
              maxLines: 1,
              style: const TextStyle(
                color: Colors.blue,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
          Tooltip(
            message: 'HTS im Browser oeffnen',
            child: IconButton(
              visualDensity: VisualDensity.compact,
              splashRadius: 16,
              iconSize: 16,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              onPressed: onOpen,
              icon: const Icon(Icons.open_in_new),
            ),
          ),
        ],
      ),
    );
  }
}

class OrderPage extends StatefulWidget {
  const OrderPage({super.key, this.initialOrderId});

  final String? initialOrderId;

  @override
  State<OrderPage> createState() => _OrderPageState();
}

@visibleForTesting
String buildItemSelectionKey(ItemOrderedRow item) {
  final id = item.ioId;
  if (id != null) {
    return 'id:$id';
  }
  return 'fallback:${item.ioOrderId}|${item.ioPos}|${item.ioItemId}|${item.ioIdi}';
}

@visibleForTesting
String resolveNextItemSelectionKey({
  required String currentSelectionKey,
  required String rowSelectionKey,
  required bool? isSelected,
}) {
  if (isSelected == true) {
    return rowSelectionKey;
  }
  return currentSelectionKey;
}

@visibleForTesting
int resolveEffectivePaymentCode({
  required int plannedPaymentCode,
  required int? actualPaymentCode,
}) {
  return actualPaymentCode ?? plannedPaymentCode;
}

@visibleForTesting
bool hasPaymentOverride({
  required int plannedPaymentCode,
  required int? actualPaymentCode,
}) {
  return actualPaymentCode != null && actualPaymentCode != plannedPaymentCode;
}

@visibleForTesting
String buildPaymentDisplayLabel({
  required int plannedPaymentCode,
  required int? actualPaymentCode,
}) {
  final plannedLabel = _paymentLabelFromCode(plannedPaymentCode);
  final actualCode = actualPaymentCode;
  if (actualCode == null || actualCode == plannedPaymentCode) {
    return plannedLabel;
  }
  final actualLabel = _paymentLabelFromCode(actualCode);
  return '$plannedLabel -> $actualLabel';
}

String _paymentLabelFromCode(int code) {
  const labels = [
    'Sonstiges',
    'PayPal',
    'Banküberweisung',
    'Kreditkarte',
    'Bar',
    'Scheck',
  ];
  if (code < 0 || code >= labels.length) return code.toString();
  return labels[code];
}

bool _isItemReturned(ItemOrderedRow item) {
  return item.ioReturned != 0;
}

@visibleForTesting
OrderRow recalculateOrderHeaderTotals({
  required OrderRow order,
  required List<ItemOrderedRow> items,
  required Customer? customer,
  required int cashPaymentCode,
  InvoiceCalculationService calculationService =
      const InvoiceCalculationService(),
}) {
  final effectiveItems = items
      .where((item) => !_isItemReturned(item))
      .toList(growable: false);

  final summedItemsValue = effectiveItems.fold<double>(
    0,
    (sum, item) => sum + item.ioTotalPrice,
  );
  final summedItemsWeight = effectiveItems.fold<double>(
    0,
    (sum, item) => sum + item.ioTotalWeight,
  );

  if (order.oPutt != 0 && order.oPayment == cashPaymentCode) {
    return order.copyWith(
      oValueGoods: summedItemsValue,
      oVatRate: 0,
      oVat: 0,
      oTotalWeight: summedItemsWeight,
      oTotalPrice: summedItemsValue,
    );
  }

  if (customer != null) {
    final totals = calculationService.calculateTotals(
      order: order,
      items: effectiveItems,
      customer: customer,
    );
    return order.copyWith(
      oValueGoods: totals.itemsNet,
      oVatRate: totals.vatRate,
      oVat: totals.vatAmount,
      oTotalWeight: totals.totalWeightInGram,
      oTotalPrice: totals.grandTotal,
    );
  }

  final vatRate = order.oVatRate;
  final isGrossBasis = order.oPriceBasis.trim().toLowerCase() == 'gross';
  final grossDivisor = 1 + (vatRate / 100);
  final double valueGoods = isGrossBasis
      ? (grossDivisor <= 0 ? summedItemsValue : summedItemsValue / grossDivisor)
      : summedItemsValue;
  final double vat = isGrossBasis
      ? summedItemsValue - valueGoods
      : (vatRate <= 0 ? 0.0 : valueGoods * (vatRate / 100));

  return order.copyWith(
    oValueGoods: valueGoods,
    oVat: vat,
    oTotalWeight: summedItemsWeight,
    oTotalPrice: valueGoods + vat + order.oShipping + order.oPaypalFee,
  );
}

enum _OrderStatusQuickFilter {
  all,
  paidNotShipped,
  shippedNotPaid,
  withPendingBackorder,
  partialReturned,
  returnedOrCanceled,
}

class _OrderPageState extends State<OrderPage> {
  final _orderRepo = const OrderRepository();
  final _customerRepo = const CustomerRepository();
  final _invoiceCalculationService = const InvoiceCalculationService();
  final _imageStorage = const ItemImageStorageService();

  List<OrderRow> _orders = [];
  List<ItemOrderedRow> _items = [];
  List<Customer> _allCustomers = [];
  List<CountryTld> _allCountries = [];
  Map<String, Customer> _customerById = {};
  Map<String, int> _pendingBackorderCountsByOrderId = {};
  Map<String, int> _returnedItemCountsByOrderId = {};

  bool _loading = true;
  String? _loadError;
  String? _selectedOrderId;
  String? _selectedItemOrderedKey;
  bool _didInitialHeaderReconciliation = false;

  int _orderSortColumnIndex = 0;
  bool _orderSortAscending = false;
  _OrderStatusQuickFilter _orderStatusQuickFilter = _OrderStatusQuickFilter.all;
  final TextEditingController _orderSearchController = TextEditingController();
  String _orderSearchQuery = '';
  final ScrollController _ordersVerticalController = ScrollController();
  final ScrollController _ordersHorizontalController = ScrollController();
  final ScrollController _itemsVerticalController = ScrollController();
  final ScrollController _itemsHorizontalController = ScrollController();
  double _splitterRatio = 0.55;
  bool _isDragging = false;
  String? _pendingInitialOrderId;

  static const double _splitterHeight = 28.0;
  static const double _minTopHeight = 200.0;
  static const double _minBottomHeight = 140.0;
  static const int _cashPaymentCode = 4;

  String _itemSelectionKey(ItemOrderedRow item) {
    return buildItemSelectionKey(item);
  }

  @override
  void initState() {
    super.initState();
    final initial = widget.initialOrderId?.trim();
    _pendingInitialOrderId = (initial == null || initial.isEmpty)
        ? null
        : initial;
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final orders = await _orderRepo.getOrders();
      final customers = await _customerRepo.getAll();
      final countries = await _customerRepo.getAllCountries();
      final customerMap = {for (final c in customers) c.cId: c};
      final pendingBackorderCountsByOrderId = await _orderRepo
          .getPendingBackorderCountsByOrderIds(
            orders.map((order) => order.oId),
          );
      final returnedItemCountsByOrderId = await _orderRepo
          .getReturnedItemCountsByOrderIds(
            orders.map((order) => order.oId),
          );

      if (!_didInitialHeaderReconciliation && orders.isNotEmpty) {
        _didInitialHeaderReconciliation = true;
        final hasReconciledChanges = await _reconcileOrderHeadersIfNeeded(
          orders,
          customerMap,
        );
        if (hasReconciledChanges) {
          if (!mounted) return;
          await _loadData();
          return;
        }
      }

      String? nextSelectedId = _selectedOrderId;
      final pendingInitialId = _pendingInitialOrderId;
      if (pendingInitialId != null &&
          orders.any((order) => order.oId == pendingInitialId)) {
        nextSelectedId = pendingInitialId;
      }
      if (nextSelectedId == null ||
          !orders.any((o) => o.oId == nextSelectedId)) {
        nextSelectedId = orders.isEmpty ? null : orders.first.oId;
      }
      _pendingInitialOrderId = null;

      List<ItemOrderedRow> items = [];
      if (nextSelectedId != null) {
        items = await _orderRepo.getItemsForOrder(nextSelectedId);
        final selectedOrder = orders.cast<OrderRow?>().firstWhere(
          (order) => order?.oId == nextSelectedId,
          orElse: () => null,
        );
        if (selectedOrder != null) {
          final customer = customerMap[selectedOrder.oCustomerId];
          final recalculatedOrder = _recalculateOrderFromItems(
            selectedOrder,
            items,
            customer,
          );
          if (_orderHeaderTotalsDiffer(selectedOrder, recalculatedOrder)) {
            await _orderRepo.saveOrder(recalculatedOrder);
            if (!mounted) return;
            await _loadData();
            return;
          }
        }
      }

      String? nextSelectedItemKey = _selectedItemOrderedKey;
      if (nextSelectedItemKey == null ||
          !items.any(
            (item) => _itemSelectionKey(item) == nextSelectedItemKey,
          )) {
        nextSelectedItemKey = items.isEmpty
            ? null
            : _itemSelectionKey(items.first);
      }

      if (!mounted) return;
      setState(() {
        _orders = orders;
        _allCustomers = customers;
        _allCountries = countries;
        _customerById = customerMap;
        _pendingBackorderCountsByOrderId = pendingBackorderCountsByOrderId;
        _returnedItemCountsByOrderId = returnedItemCountsByOrderId;
        _selectedOrderId = nextSelectedId;
        _items = items;
        _selectedItemOrderedKey = nextSelectedItemKey;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Aufträge konnten nicht geladen werden: $error';
        _orders = [];
        _items = [];
        _selectedOrderId = null;
        _selectedItemOrderedKey = null;
        _pendingBackorderCountsByOrderId = {};
        _returnedItemCountsByOrderId = {};
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _orderSearchController.dispose();
    _ordersVerticalController.dispose();
    _ordersHorizontalController.dispose();
    _itemsVerticalController.dispose();
    _itemsHorizontalController.dispose();
    super.dispose();
  }

  Future<void> _loadItemsForSelected() async {
    final id = _selectedOrderId;
    if (id == null) {
      setState(() => _items = []);
      return;
    }
    try {
      final items = await _orderRepo.getItemsForOrder(id);
      final selectedOrder = _orders.cast<OrderRow?>().firstWhere(
        (order) => order?.oId == id,
        orElse: () => null,
      );
      if (selectedOrder != null) {
        final customer = _customerById[selectedOrder.oCustomerId];
        final recalculatedOrder = _recalculateOrderFromItems(
          selectedOrder,
          items,
          customer,
        );
        if (_orderHeaderTotalsDiffer(selectedOrder, recalculatedOrder)) {
          await _orderRepo.saveOrder(recalculatedOrder);
          if (!mounted) return;
          await _loadData();
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _items = items;
        if (_selectedItemOrderedKey == null ||
            !items.any(
              (item) => _itemSelectionKey(item) == _selectedItemOrderedKey,
            )) {
          _selectedItemOrderedKey = items.isEmpty
              ? null
              : _itemSelectionKey(items.first);
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _items = [];
        _selectedItemOrderedKey = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Positionen konnten nicht geladen werden: $error'),
        ),
      );
    }
  }

  Future<void> _refreshSelectedOrderFromItems() async {
    final order = _selectedOrder;
    if (order == null) {
      return;
    }

    try {
      final items = await _orderRepo.getItemsForOrder(order.oId);
      final customer = _customerById[order.oCustomerId];
      final updatedOrder = _recalculateOrderFromItems(order, items, customer);

      await _orderRepo.saveOrder(updatedOrder);

      final nextOrders = _orders
          .map(
            (current) =>
                current.oId == updatedOrder.oId ? updatedOrder : current,
          )
          .toList(growable: false);
      final pendingBackorderCountsByOrderId = await _orderRepo
          .getPendingBackorderCountsByOrderIds(
            nextOrders.map((entry) => entry.oId),
          );
      final returnedItemCountsByOrderId = await _orderRepo
          .getReturnedItemCountsByOrderIds(
            nextOrders.map((entry) => entry.oId),
          );

      if (!mounted) return;
      setState(() {
        _orders = nextOrders;
        _items = items;
        _pendingBackorderCountsByOrderId = pendingBackorderCountsByOrderId;
        _returnedItemCountsByOrderId = returnedItemCountsByOrderId;

        if (_selectedItemOrderedKey == null ||
            !items.any(
              (item) => _itemSelectionKey(item) == _selectedItemOrderedKey,
            )) {
          _selectedItemOrderedKey = items.isEmpty
              ? null
              : _itemSelectionKey(items.first);
        }
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Positionen konnten nicht aktualisiert werden: $error'),
        ),
      );
      await _loadData();
    }
  }

  OrderRow _recalculateOrderFromItems(
    OrderRow order,
    List<ItemOrderedRow> items,
    Customer? customer,
  ) {
    return recalculateOrderHeaderTotals(
      order: order,
      items: items,
      customer: customer,
      cashPaymentCode: _cashPaymentCode,
      calculationService: _invoiceCalculationService,
    );
  }

  bool _orderHeaderTotalsDiffer(OrderRow current, OrderRow recalculated) {
    const epsilon = 0.005;
    bool differs(double a, double b) => (a - b).abs() > epsilon;
    return differs(current.oValueGoods, recalculated.oValueGoods) ||
        differs(current.oVatRate, recalculated.oVatRate) ||
        differs(current.oVat, recalculated.oVat) ||
        differs(current.oTotalWeight, recalculated.oTotalWeight) ||
        differs(current.oTotalPrice, recalculated.oTotalPrice);
  }

  Future<bool> _reconcileOrderHeadersIfNeeded(
    List<OrderRow> orders,
    Map<String, Customer> customerMap,
  ) async {
    var hasChanges = false;
    for (final order in orders) {
      final items = await _orderRepo.getItemsForOrder(order.oId);
      final customer = customerMap[order.oCustomerId];
      final recalculated = _recalculateOrderFromItems(order, items, customer);
      if (_orderHeaderTotalsDiffer(order, recalculated)) {
        await _orderRepo.saveOrder(recalculated);
        hasChanges = true;
      }
    }
    return hasChanges;
  }

  String _customerName(String customerId) {
    final c = _customerById[customerId];
    if (c == null) return customerId;
    return '${c.cLastName}, ${c.cFirstName}';
  }

  String _customerCompany(String customerId) {
    final c = _customerById[customerId];
    if (c == null) {
      return '';
    }
    final company = c.cCompany.trim();
    if (company.isEmpty || company == '-') {
      return '';
    }
    return company;
  }

  Future<bool> _openMapInBrowser(String mapUrl) async {
    final uri = Uri.tryParse(mapUrl);
    if (uri == null) {
      return false;
    }
    for (final mode in [
      LaunchMode.externalApplication,
      LaunchMode.platformDefault,
    ]) {
      try {
        if (await launchUrl(uri, mode: mode)) {
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  void _showOrderDeliveryMapDialog(OrderRow order) {
    final lat = order.oDeliveryLat;
    final lon = order.oDeliveryLon;

    if ((lat == 0 && lon == 0) || lat.isNaN || lon.isNaN) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Keine gültigen Koordinaten für Lieferadresse vorhanden.',
          ),
        ),
      );
      return;
    }

    final mapUrl =
        'https://www.openstreetmap.org/?mlat=$lat&mlon=$lon#map=17/$lat/$lon';
    final location = LatLng(lat, lon);
    final mapController = MapController();
    final label = _endCustomerLabel(order) == 'Dito'
        ? _customerName(order.oCustomerId)
        : _endCustomerLabel(order);

    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (routeContext) => Scaffold(
          appBar: AppBar(
            title: Text('Location: $label'),
            actions: [
              IconButton(
                tooltip: 'Im Browser öffnen',
                onPressed: () async {
                  final opened = await _openMapInBrowser(mapUrl);
                  if (opened && routeContext.mounted) {
                    Navigator.of(routeContext).pop();
                  }
                },
                icon: const Icon(Icons.open_in_new),
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Stack(
                    children: [
                      FlutterMap(
                        mapController: mapController,
                        options: MapOptions(
                          initialCenter: location,
                          initialZoom: 16,
                        ),
                        children: [
                          TileLayer(
                            urlTemplate:
                                'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                            userAgentPackageName: 'com.example.arrow_ops',
                          ),
                          MarkerLayer(
                            markers: [
                              Marker(
                                width: 42,
                                height: 42,
                                point: location,
                                child: const Icon(
                                  Icons.location_pin,
                                  color: Colors.red,
                                  size: 40,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Material(
                              color: Colors.white,
                              elevation: 2,
                              borderRadius: BorderRadius.circular(4),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(4),
                                onTap: () => mapController.move(
                                  mapController.camera.center,
                                  mapController.camera.zoom + 1,
                                ),
                                child: const Padding(
                                  padding: EdgeInsets.all(6),
                                  child: Icon(Icons.add, size: 20),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Material(
                              color: Colors.white,
                              elevation: 2,
                              borderRadius: BorderRadius.circular(4),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(4),
                                onTap: () => mapController.move(
                                  mapController.camera.center,
                                  mapController.camera.zoom - 1,
                                ),
                                child: const Padding(
                                  padding: EdgeInsets.all(6),
                                  child: Icon(Icons.remove, size: 20),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SelectableText('Lat: $lat, Lon: $lon'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _endCustomerLabel(OrderRow order) {
    if (order.oDeliveryAddressDifferent == 0) {
      return 'Dito';
    }

    final name = order.oDeliveryName.trim();
    final city = order.oDeliveryCity.trim();
    final safeName = (name.isEmpty || name == '-') ? '-' : name;
    final safeCity = (city.isEmpty || city == '-') ? '-' : city;
    return '$safeName, $safeCity';
  }

  String _puttLabel(int value) => value != 0 ? 'Ja' : '-';

  String _formatDate(String raw) => raw.trim().isEmpty ? '-' : raw.trim();

  Widget _buildBackorderStatusCell(ItemOrderedRow item) {
    final isPending = item.ioBackorderPending != 0;
    final isCompleted = item.ioBackorderCompleted != 0;
    final etaRaw = item.ioBackorderEta.trim();
    final eta = (etaRaw.isEmpty || etaRaw == '-') ? '-' : etaRaw;

    if (isPending) {
      return Tooltip(
        message: eta == '-'
            ? 'Nachlieferung offen'
            : 'Nachlieferung offen, voraussichtlich: $eta',
        child: Icon(
          Icons.local_shipping_outlined,
          size: 18,
          color: Colors.orange.shade700,
        ),
      );
    }

    if (isCompleted) {
      return Tooltip(
        message: 'Nachlieferung erfolgt',
        child: Icon(Icons.check_circle, size: 18, color: Colors.green.shade700),
      );
    }

    return const SizedBox.shrink();
  }

  Uri _trackingUri(String trackingCode) {
    final encodedTrackingCode = Uri.encodeComponent(trackingCode.trim());
    return Uri.parse('https://parcelsapp.com/de/tracking/$encodedTrackingCode');
  }

  String _trackingCodeForLink(String rawTrackingCode) {
    final normalized = rawTrackingCode.trim();
    if (normalized.isEmpty || normalized == '-') {
      return '';
    }

    var candidate = normalized;
    final firstWhitespace = normalized.indexOf(RegExp(r'\s'));
    if (firstWhitespace >= 0 && firstWhitespace + 1 < normalized.length) {
      candidate = normalized.substring(firstWhitespace + 1).trimLeft();
    }

    if (candidate.isEmpty) {
      return '';
    }

    final firstToken = candidate.split(RegExp(r'\s+')).first.trim();
    final alphanumericOnly = firstToken.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    return alphanumericOnly;
  }

  Future<void> _openTrackingCode(String trackingCode) async {
    final normalized = _trackingCodeForLink(trackingCode);
    if (normalized.isEmpty) {
      return;
    }

    final launched = await launchUrl(
      _trackingUri(normalized),
      mode: LaunchMode.externalApplication,
    );

    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Tracking-Link konnte nicht geöffnet werden: $normalized',
          ),
        ),
      );
    }
  }

  Widget _buildTrackingCodeCell(String trackingCode) {
    final normalized = _trackingCodeForLink(trackingCode);
    if (normalized.isEmpty) {
      return const Text('-');
    }

    return InkWell(
      onTap: () => _openTrackingCode(normalized),
      child: Text(
        normalized,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.blue,
          decoration: TextDecoration.underline,
        ),
      ),
    );
  }

  String _formatDecimal(double v, int digits) =>
      v.toStringAsFixed(digits).replaceAll('.', ',');

  String _csvEscape(String value) {
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  String _buildFileTimestamp(DateTime value) {
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    final year = value.year.toString().padLeft(4, '0');
    final month = twoDigits(value.month);
    final day = twoDigits(value.day);
    final hour = twoDigits(value.hour);
    final minute = twoDigits(value.minute);
    final second = twoDigits(value.second);
    return '$year$month${day}_$hour$minute$second';
  }

  Future<String?> _defaultPickerDirectory() async {
    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        final desktop = Directory(p.join(home, 'Desktop'));
        if (desktop.existsSync()) {
          return desktop.path;
        }
      }
    }
    final docsDir = await getApplicationDocumentsDirectory();
    return docsDir.path;
  }

  Future<void> _exportPendingBackorderCsv() async {
    if (_orders.isEmpty) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Keine Aufträge vorhanden.')),
      );
      return;
    }

    setState(() => _loading = true);
    try {
      final buffer = StringBuffer(
        'order_id,position,customer_id,customer_name,article_id,article_label,description,quantity,backorder_eta,delivery_date,payment_date,tracking_code\n',
      );

      var rowCount = 0;
      for (final order in _orders) {
        final items = await _orderRepo.getItemsForOrder(order.oId);
        final pendingItems = items.where(
          (item) => item.ioBackorderPending != 0,
        );
        final customerName = _customerName(order.oCustomerId);

        for (final item in pendingItems) {
          final description = _positionDescription(item, order.oLanguage);
          buffer.writeln(
            '${_csvEscape(order.oId)},${_csvEscape(item.ioPos.toString())},${_csvEscape(order.oCustomerId)},${_csvEscape(customerName)},${_csvEscape(item.ioItemId.toString())},${_csvEscape(item.ioIdi)},${_csvEscape(description)},${_csvEscape(item.ioQuantity.toString())},${_csvEscape(item.ioBackorderEta.trim())},${_csvEscape(order.oDelivery.trim())},${_csvEscape(order.oPayDate.trim())},${_csvEscape(order.oTrackingCode.trim())}',
          );
          rowCount += 1;
        }
      }

      if (rowCount == 0) {
        if (!mounted) {
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Keine offenen Nachlieferungspositionen gefunden.'),
          ),
        );
        return;
      }

      final initialDirectory = await _defaultPickerDirectory();
      final fileName =
          'backorder_report_${_buildFileTimestamp(DateTime.now())}.csv';

      String? targetPath;
      if (Platform.isMacOS) {
        targetPath = (await FilePicker.saveFile(
          dialogTitle: 'Nachlieferungsreport als CSV exportieren',
          fileName: fileName,
          bytes: Uint8List(0),
          initialDirectory: initialDirectory,
          type: FileType.custom,
          allowedExtensions: const ['csv'],
        ))?.toFilePath();
      }

      targetPath ??= p.join(
        (await getApplicationDocumentsDirectory()).path,
        fileName,
      );

      await File(targetPath).writeAsString(buffer.toString());

      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Nachlieferungsreport ($rowCount Positionen) exportiert nach: $targetPath',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Export fehlgeschlagen: $error')));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  bool _isUsdOrder(OrderRow order) {
    return order.oCurrency.trim().toUpperCase() == 'USD';
  }

  double? _orderNetValueEur(OrderRow order) {
    if (_isUsdOrder(order)) {
      if (order.oFxToEur <= 0) {
        return null;
      }
      return order.oValueGoods * order.oFxToEur;
    }
    return order.oValueGoods;
  }

  String _formatOrderNetValueEur(OrderRow order) {
    final value = _orderNetValueEur(order);
    if (value == null) {
      return '-';
    }
    return _formatDecimal(value, 2);
  }

  Uri _htsUri(String htsCode) {
    final encodedHtsCode = Uri.encodeComponent(htsCode.trim());
    return Uri.parse('https://www.zolltarifnummern.de/2026/$encodedHtsCode');
  }

  Future<void> _openHtsUrl(String htsCode) async {
    final normalized = htsCode.trim();
    if (normalized.isEmpty || normalized == '-') {
      return;
    }

    final launched = await launchUrl(
      _htsUri(normalized),
      mode: LaunchMode.externalApplication,
    );

    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('HTS-Link konnte nicht geöffnet werden: $normalized'),
        ),
      );
    }
  }

  DataCell _numericCell(
    String value, {
    VoidCallback? onTap,
    VoidCallback? onDoubleTap,
  }) {
    return DataCell(
      Align(alignment: Alignment.centerRight, child: Text(value)),
      onTap: onTap,
      onDoubleTap: onDoubleTap,
    );
  }

  DataCell _selectableNumericCell(String value) {
    return DataCell(
      SelectionArea(
        child: Align(
          alignment: Alignment.centerRight,
          child: SelectableText(value),
        ),
      ),
    );
  }

  DataCell _currencyCell(
    OrderRow order, {
    VoidCallback? onTap,
    VoidCallback? onDoubleTap,
  }) {
    final isUsd = order.oCurrency.trim().toUpperCase() == 'USD';
    final missingFx = isUsd && order.oFxToEur <= 0;

    return DataCell(
      Row(
        children: [
          Text(order.oCurrency),
          if (missingFx) ...[
            const SizedBox(width: 6),
            const Tooltip(
              message: 'USD ohne gueltigen USD→EUR Kurs',
              child: Icon(
                Icons.warning_amber_rounded,
                size: 16,
                color: Colors.orange,
              ),
            ),
          ],
        ],
      ),
      onTap: onTap,
      onDoubleTap: onDoubleTap,
    );
  }

  DataCell _singleLineCell(
    String value, {
    String? tooltip,
    TextStyle? style,
    VoidCallback? onTap,
    VoidCallback? onDoubleTap,
  }) {
    final label = value.trim().isEmpty ? '-' : value;
    final tooltipText = (tooltip ?? value).trim();
    final textWidget = Text(
      label,
      style: style,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
    );

    return DataCell(
      tooltipText.isEmpty || tooltipText == '-'
          ? textWidget
          : Tooltip(message: tooltipText, child: textWidget),
      onTap: onTap,
      onDoubleTap: onDoubleTap,
    );
  }

  DataCell _htsLinkCell(
    String htsCode, {
    VoidCallback? onTap,
    VoidCallback? onDoubleTap,
  }) {
    final normalized = htsCode.trim();
    if (normalized.isEmpty || normalized == '-') {
      return _singleLineCell('-', onTap: onTap, onDoubleTap: onDoubleTap);
    }

    return DataCell(
      HtsCodeCellContent(
        code: normalized,
        onOpen: () => _openHtsUrl(normalized),
        onDoubleTap: onDoubleTap,
      ),
      onTap: onTap,
    );
  }

  Widget _buildOrderedItemImageCell(String imagePath) {
    final normalized = imagePath.trim();
    if (normalized.isEmpty || normalized == '-') {
      return const Text('-');
    }

    return FutureBuilder<String?>(
      future: _imageStorage.resolveAbsolutePath(normalized),
      builder: (context, snapshot) {
        final resolvedPath = snapshot.data?.trim();
        if (resolvedPath == null || resolvedPath.isEmpty) {
          return const Icon(Icons.broken_image_outlined, size: 18);
        }

        final file = File(resolvedPath);
        if (!file.existsSync()) {
          return const Icon(Icons.broken_image_outlined, size: 18);
        }

        return ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: InkWell(
            onTap: () => _showOrderedItemImageDialog(file),
            child: Container(
              width: 40,
              height: 40,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Image.file(
                file,
                fit: BoxFit.contain,
                errorBuilder: (_, error, stackTrace) =>
                    const Icon(Icons.broken_image_outlined, size: 18),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showOrderedItemImageDialog(File file) async {
    if (!file.existsSync()) {
      return;
    }

    final transformController = TransformationController();

    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: SizedBox(
          width: 900,
          height: 620,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  onDoubleTap: () {
                    transformController.value = Matrix4.identity();
                  },
                  child: InteractiveViewer(
                    transformationController: transformController,
                    minScale: 0.6,
                    maxScale: 5,
                    child: Image.file(
                      file,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) =>
                          const Center(
                            child: Text('Bild konnte nicht geladen werden.'),
                          ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: FilledButton.tonalIcon(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                  label: const Text('Schliessen'),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    transformController.dispose();
  }

  String _paymentLabel(int code) {
    return _paymentLabelFromCode(code);
  }

  int _effectivePaymentCode(OrderRow order) {
    return resolveEffectivePaymentCode(
      plannedPaymentCode: order.oPayment,
      actualPaymentCode: order.oPaymentActual,
    );
  }

  String _paymentDisplayLabel(OrderRow order) {
    return buildPaymentDisplayLabel(
      plannedPaymentCode: order.oPayment,
      actualPaymentCode: order.oPaymentActual,
    );
  }

  bool _hasPaymentOverride(OrderRow order) {
    return hasPaymentOverride(
      plannedPaymentCode: order.oPayment,
      actualPaymentCode: order.oPaymentActual,
    );
  }

  String _positionDescription(ItemOrderedRow item, String orderLanguage) {
    final isGerman = orderLanguage.trim().toUpperCase() == 'DE';
    final primary = isGerman
        ? item.ioDescriptionDeLong.trim()
        : item.ioDescriptionEnLong.trim();
    if (primary.isNotEmpty) {
      return primary;
    }

    final fallback = isGerman
        ? item.ioDescriptionEnLong.trim()
        : item.ioDescriptionDeLong.trim();
    if (fallback.isNotEmpty) {
      return fallback;
    }

    return '-';
  }

  Future<void> _showPositionDescriptionDialog(String description) async {
    final text = description.trim().isEmpty ? '-' : description.trim();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Beschreibung'),
        content: SizedBox(
          width: 720,
          child: SingleChildScrollView(child: SelectableText(text)),
        ),
        actions: [
          FilledButton.tonal(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Schliessen'),
          ),
        ],
      ),
    );
  }

  bool _matchesOrderSearch(OrderRow order, String normalizedQuery) {
    if (normalizedQuery.isEmpty) {
      return true;
    }
    final deliveryCountryId = order.oDeliveryCountryId.trim();
    final deliveryCountryName = deliveryCountryId.isEmpty
        ? ''
        : _allCountries
              .firstWhere(
                (c) =>
                    c.coTld.trim().toLowerCase() ==
                    deliveryCountryId.toLowerCase(),
                orElse: () => const CountryTld(coTld: '', coName: ''),
              )
              .coName
              .trim();

    final haystack = <String>[
      order.oId,
      _customerName(order.oCustomerId),
      _endCustomerLabel(order),
      _customerCompany(order.oCustomerId),
      order.oCustomerId,
      order.oTradeShow,
      _puttLabel(order.oPutt),
      order.oTrackingCode,
      _paymentLabel(order.oPayment),
      _paymentLabel(_effectivePaymentCode(order)),
      _paymentDisplayLabel(order),
      _hasPendingBackorder(order) ? 'nachlieferung backorder pending' : '',
      _orderLifecycleStatusLabel(order),
      deliveryCountryId,
      deliveryCountryName,
      order.oDate,
      order.oPayDate,
      order.oDelivery,
    ].map((value) => value.trim().toLowerCase()).join(' ');

    return haystack.contains(normalizedQuery);
  }

  bool _hasPayDate(OrderRow order) {
    final normalized = order.oPayDate.trim();
    return normalized.isNotEmpty && normalized != '-';
  }

  bool _hasDeliveryDate(OrderRow order) {
    final normalized = order.oDelivery.trim();
    return normalized.isNotEmpty && normalized != '-';
  }

  bool _matchesOrderStatusQuickFilter(OrderRow order) {
    final hasPayDate = _hasPayDate(order);
    final hasDeliveryDate = _hasDeliveryDate(order);
    final hasPendingBackorder = _hasPendingBackorder(order);
    final hasPartialReturn = _hasReturnedItems(order) && !_isReturnedCancelled(order);
    final isReturnedOrCanceled = order.oCanceled != 0 || order.oReturned != 0;
    switch (_orderStatusQuickFilter) {
      case _OrderStatusQuickFilter.all:
        return true;
      case _OrderStatusQuickFilter.paidNotShipped:
        return hasPayDate && !hasDeliveryDate;
      case _OrderStatusQuickFilter.shippedNotPaid:
        return hasDeliveryDate && !hasPayDate;
      case _OrderStatusQuickFilter.withPendingBackorder:
        return hasPendingBackorder;
      case _OrderStatusQuickFilter.partialReturned:
        return hasPartialReturn;
      case _OrderStatusQuickFilter.returnedOrCanceled:
        return isReturnedOrCanceled;
    }
  }

  bool _hasPendingBackorder(OrderRow order) {
    return (_pendingBackorderCountsByOrderId[order.oId] ?? 0) > 0;
  }

  bool _hasReturnedItems(OrderRow order) {
    return (_returnedItemCountsByOrderId[order.oId] ?? 0) > 0;
  }

  int _pendingBackorderCountForOrder(OrderRow? order) {
    if (order == null) {
      return 0;
    }
    return _pendingBackorderCountsByOrderId[order.oId] ?? 0;
  }

  bool _isReturnedCancelled(OrderRow order) {
    return order.oCanceled != 0 && order.oReturned != 0;
  }

  String _orderLifecycleStatusLabel(OrderRow order) {
    if (_isReturnedCancelled(order)) {
      return 'Retoure';
    }
    if (_hasReturnedItems(order)) {
      return 'Teilretoure';
    }
    if (order.oCanceled != 0) {
      return 'Storniert';
    }
    final isPaid = order.oPayDate.trim().isNotEmpty;
    final isShipped = order.oDelivery.trim().isNotEmpty;
    if (isPaid && isShipped) {
      return 'Abgeschlossen';
    }
    return 'Aktiv';
  }

  List<OrderRow> _sortedOrders() {
    final normalizedQuery = _orderSearchQuery.trim().toLowerCase();
    final result = _orders
        .where((order) => _matchesOrderSearch(order, normalizedQuery))
        .where(_matchesOrderStatusQuickFilter)
        .toList(growable: false);

    if (_orderStatusQuickFilter != _OrderStatusQuickFilter.all) {
      result.sort((a, b) => b.oId.compareTo(a.oId));
      return result;
    }

    result.sort((a, b) {
      int cmp;
      switch (_orderSortColumnIndex) {
        case 0:
          cmp = a.oId.compareTo(b.oId);
        case 1:
          cmp = _customerName(
            a.oCustomerId,
          ).compareTo(_customerName(b.oCustomerId));
        case 2:
          cmp = _endCustomerLabel(a).compareTo(_endCustomerLabel(b));
        case 3:
          cmp = a.oTradeShow.compareTo(b.oTradeShow);
        case 4:
          cmp = a.oPutt.compareTo(b.oPutt);
        case 5:
          cmp = a.oCurrency.compareTo(b.oCurrency);
        case 6:
          cmp = a.oValueGoods.compareTo(b.oValueGoods);
        case 7:
          cmp = a.oVat.compareTo(b.oVat);
        case 8:
          cmp = (a.oValueGoods + a.oVat).compareTo(b.oValueGoods + b.oVat);
        case 9:
          cmp = a.oTotalWeight.compareTo(b.oTotalWeight);
        case 10:
          cmp = a.oShipping.compareTo(b.oShipping);
        case 11:
          cmp = a.oTrackingCode.compareTo(b.oTrackingCode);
        case 12:
          cmp = _effectivePaymentCode(a).compareTo(_effectivePaymentCode(b));
        case 13:
          cmp = a.oPaypalFee.compareTo(b.oPaypalFee);
        case 14:
          cmp = a.oTotalPrice.compareTo(b.oTotalPrice);
        case 15:
          cmp = a.oPayDate.compareTo(b.oPayDate);
        case 16:
          cmp = a.oDelivery.compareTo(b.oDelivery);
        default:
          cmp = a.oId.compareTo(b.oId);
      }
      return _orderSortAscending ? cmp : -cmp;
    });
    return result;
  }

  Future<void> _showOrderForm({OrderRow? initialValue}) async {
    final latestCustomers = await _customerRepo.getAll();
    final latestCountries = await _customerRepo.getAllCountries();
    if (!mounted) return;
    setState(() {
      _allCustomers = latestCustomers;
      _allCountries = latestCountries;
      _customerById = {for (final c in latestCustomers) c.cId: c};
    });

    var canEditOrderId = true;
    var assignedItems = const <ItemOrderedRow>[];
    if (initialValue != null) {
      assignedItems = await _orderRepo.getItemsForOrder(initialValue.oId);
      if (!mounted) return;
      canEditOrderId = assignedItems.isEmpty;
    }

    final availableTradeShows = _orders
        .map((order) => order.oTradeShow.trim())
        .where((value) => value.isNotEmpty)
        .toSet()
        .toList(growable: false)
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    final result = await showDialog<dynamic>(
      context: context,
      barrierDismissible: false,
      builder: (context) => OrderFormDialog(
        allCustomers: _allCustomers,
        allCountries: _allCountries,
        availableTradeShows: availableTradeShows,
        initialValue: initialValue,
        canEditOrderId: canEditOrderId,
        assignedItems: assignedItems,
      ),
    );

    if (result == 'new_customer') {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bitte zuerst den neuen Kunden anlegen.')),
      );
      return;
    }

    if (result is String && result.startsWith('open_customer:')) {
      final customerId = result.substring('open_customer:'.length).trim();
      if (customerId.isNotEmpty && mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CustomerPage(
              showModuleNavigation: false,
              initialCustomerId: customerId,
              openInitialCustomerDetails: true,
            ),
          ),
        );
      }
      return;
    }

    if (result is! OrderRow) return;

    await _orderRepo.saveOrder(result, originalOrderId: initialValue?.oId);
    if (initialValue != null && initialValue.oLanguage != result.oLanguage) {
      await _orderRepo.syncItemDescriptionsFromCatalogueForOrder(result.oId);
    }
    await _loadData();
    if (!mounted) return;
    setState(() => _selectedOrderId = result.oId);
  }

  Future<void> _deleteOrder(OrderRow order) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Auftrag löschen?'),
        content: Text(
          'Auftrag ${order.oId} wird inklusive aller Positionen gelöscht.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _orderRepo.deleteOrder(order.oId);
    await _loadData();
  }

  Future<void> _showItemOrderedForm({ItemOrderedRow? initialValue}) async {
    final order = _selectedOrder;
    if (order == null) {
      return;
    }

    late final List<ItemCatalogueRow> latestSelectableItems;
    try {
      latestSelectableItems = await _orderRepo.getSelectableCatalogueItems();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Artikel konnten nicht geladen werden: $error')),
      );
      return;
    }

    final nextPos =
        initialValue?.ioPos ?? await _orderRepo.nextItemOrderedPos(order.oId);
    if (!mounted) return;

    final result = await showDialog<ItemOrderedRow>(
      context: context,
      barrierDismissible: false,
      builder: (context) => ItemOrderedFormDialog(
        orderId: order.oId,
        orderLanguage: order.oLanguage,
        orderPriceBasis: order.oPriceBasis,
        isDealerCustomer: order.oDealer == 1,
        availableItems: latestSelectableItems,
        initialPos: nextPos,
        initialValue: initialValue,
      ),
    );

    if (result == null) return;
    await _orderRepo.saveItemOrdered(result);
    await _refreshSelectedOrderFromItems();
  }

  ItemOrderedRow? get _selectedItemOrdered {
    final key = _selectedItemOrderedKey;
    if (key == null) return null;
    return _items.cast<ItemOrderedRow?>().firstWhere(
      (item) => item != null && _itemSelectionKey(item) == key,
      orElse: () => null,
    );
  }

  Future<void> _deleteSelectedItemOrdered() async {
    final selected = _selectedItemOrdered;
    if (selected == null || selected.ioId == null) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Position löschen?'),
        content: Text(
          'Position ${selected.ioPos.toString().padLeft(2, '0')} (${selected.ioIdi}) wird gelöscht.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _orderRepo.deleteItemOrdered(selected.ioId!);
    await _refreshSelectedOrderFromItems();
  }

  void _onOrderSort(int columnIndex, bool ascending) {
    setState(() {
      _orderSortColumnIndex = columnIndex;
      _orderSortAscending = ascending;
    });
  }

  OrderRow? get _selectedOrder {
    final id = _selectedOrderId;
    if (id == null) return null;
    return _orders.cast<OrderRow?>().firstWhere(
      (o) => o?.oId == id,
      orElse: () => null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final loadError = _loadError;
    return Scaffold(
      appBar: AppBar(title: const Text('Aufträge')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : loadError != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(loadError, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _loadData,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Erneut laden'),
                    ),
                  ],
                ),
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final totalH = constraints.maxHeight;
                final availableH = (totalH - _splitterHeight).clamp(
                  0.0,
                  double.infinity,
                );
                final minCombined = _minTopHeight + _minBottomHeight;

                late final double topH;
                if (availableH <= minCombined) {
                  topH = availableH * _splitterRatio;
                } else {
                  topH = (availableH * _splitterRatio).clamp(
                    _minTopHeight,
                    availableH - _minBottomHeight,
                  );
                }
                final bottomH = (availableH - topH).clamp(0.0, double.infinity);

                return Column(
                  children: [
                    SizedBox(height: topH, child: _buildOrderTable()),
                    _buildSplitter(totalH),
                    SizedBox(height: bottomH, child: _buildItemsTable()),
                  ],
                );
              },
            ),
    );
  }

  Widget _buildSplitter(double totalH) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: (_) => setState(() => _isDragging = true),
      onVerticalDragEnd: (_) => setState(() => _isDragging = false),
      onVerticalDragUpdate: (details) {
        final availableH = (totalH - _splitterHeight).clamp(
          0.0,
          double.infinity,
        );
        final minCombined = _minTopHeight + _minBottomHeight;

        setState(() {
          final baseTop = _splitterRatio * availableH;
          final targetTop = baseTop + details.delta.dy;

          late final double newTopH;
          if (availableH <= minCombined) {
            newTopH = targetTop.clamp(0.0, availableH);
          } else {
            newTopH = targetTop.clamp(
              _minTopHeight,
              availableH - _minBottomHeight,
            );
          }

          _splitterRatio = availableH <= 0
              ? _splitterRatio
              : (newTopH / availableH);
          _splitterRatio = _splitterRatio.clamp(0.1, 0.9);
        });
      },
      child: Container(
        height: _splitterHeight,
        color: _isDragging
            ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.12)
            : Theme.of(context).dividerColor.withValues(alpha: 0.15),
        child: const Center(child: Icon(Icons.drag_handle, size: 18)),
      ),
    );
  }

  Widget _buildOrderTable() {
    final sorted = _sortedOrders();
    final selectedOrder = _selectedOrder;
    final selectedOrderPendingBackorderCount = _pendingBackorderCountForOrder(
      selectedOrder,
    );
    final normalizedQuery = _orderSearchQuery.trim().toLowerCase();
    final returnedOrCanceledCount = _orders
        .where(
          (order) =>
              _matchesOrderSearch(order, normalizedQuery) &&
          (order.oCanceled != 0 || order.oReturned != 0),
      )
      .length;
    final partialReturnedCount = _orders
      .where(
        (order) =>
          _matchesOrderSearch(order, normalizedQuery) &&
          _hasReturnedItems(order) &&
          !_isReturnedCancelled(order),
        )
        .length;
    final showNetEurColumn =
        _orderSearchQuery.trim().isNotEmpty && sorted.any(_isUsdOrder);

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Toolbar
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  _orderSearchQuery.trim().isEmpty
                      ? 'Bestellungen (${_orders.length})'
                      : 'Bestellungen (${sorted.length} / ${_orders.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Chip(
                  avatar: Icon(
                    selectedOrderPendingBackorderCount > 0
                        ? Icons.local_shipping_outlined
                        : Icons.check_circle_outline,
                    size: 16,
                    color: selectedOrderPendingBackorderCount > 0
                        ? Colors.orange.shade800
                        : Colors.green.shade700,
                  ),
                  label: Text(
                    selectedOrderPendingBackorderCount > 0
                        ? 'Nachlieferung offen: $selectedOrderPendingBackorderCount'
                        : 'Keine Nachlieferung offen',
                  ),
                  side: BorderSide(
                    color: selectedOrderPendingBackorderCount > 0
                        ? Colors.orange.shade300
                        : Colors.green.shade300,
                  ),
                ),
                FilledButton.icon(
                  onPressed: _loading ? null : () => _showOrderForm(),
                  icon: const Icon(Icons.add),
                  label: const Text('Neu'),
                ),
                OutlinedButton.icon(
                  onPressed: _loading || _selectedOrder == null
                      ? null
                      : () => _showOrderForm(initialValue: _selectedOrder),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Bearbeiten'),
                ),
                OutlinedButton.icon(
                  onPressed: _loading || _selectedOrder == null
                      ? null
                      : () => _deleteOrder(_selectedOrder!),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Löschen'),
                ),
                OutlinedButton.icon(
                  onPressed: _loading ? null : _exportPendingBackorderCsv,
                  icon: const Icon(Icons.file_download_outlined),
                  label: const Text('Nachlieferung CSV'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _orderSearchController,
              decoration: InputDecoration(
                labelText: 'Bestellungen suchen',
                hintText:
                    'Auftrags-ID, Kunde, Endkunde, Firma, Trade Show, Trackingcode, Zahlart, Datum',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _orderSearchQuery.trim().isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Suche löschen',
                        onPressed: () {
                          _orderSearchController.clear();
                          setState(() => _orderSearchQuery = '');
                        },
                        icon: const Icon(Icons.clear),
                      ),
                border: const OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _orderSearchQuery = value),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Alle'),
                  selected:
                      _orderStatusQuickFilter == _OrderStatusQuickFilter.all,
                  onSelected: (_) {
                    setState(() {
                      _orderStatusQuickFilter = _OrderStatusQuickFilter.all;
                    });
                  },
                ),
                ChoiceChip(
                  label: const Text('Bezahlt und nicht versendet'),
                  selected:
                      _orderStatusQuickFilter ==
                      _OrderStatusQuickFilter.paidNotShipped,
                  onSelected: (_) {
                    setState(() {
                      _orderStatusQuickFilter =
                          _OrderStatusQuickFilter.paidNotShipped;
                    });
                  },
                ),
                ChoiceChip(
                  label: const Text('Versendet und nicht bezahlt'),
                  selected:
                      _orderStatusQuickFilter ==
                      _OrderStatusQuickFilter.shippedNotPaid,
                  onSelected: (_) {
                    setState(() {
                      _orderStatusQuickFilter =
                          _OrderStatusQuickFilter.shippedNotPaid;
                    });
                  },
                ),
                ChoiceChip(
                  label: const Text('Mit Nachlieferung'),
                  selected:
                      _orderStatusQuickFilter ==
                      _OrderStatusQuickFilter.withPendingBackorder,
                  onSelected: (_) {
                    setState(() {
                      _orderStatusQuickFilter =
                          _OrderStatusQuickFilter.withPendingBackorder;
                    });
                  },
                ),
                ChoiceChip(
                  label: Text('Teilretoure ($partialReturnedCount)'),
                  selected:
                      _orderStatusQuickFilter ==
                      _OrderStatusQuickFilter.partialReturned,
                  onSelected: (_) {
                    setState(() {
                      _orderStatusQuickFilter =
                          _OrderStatusQuickFilter.partialReturned;
                    });
                  },
                ),
                ChoiceChip(
                  label: Text('Retoure/Storno ($returnedOrCanceledCount)'),
                  selected:
                      _orderStatusQuickFilter ==
                      _OrderStatusQuickFilter.returnedOrCanceled,
                  onSelected: (_) {
                    setState(() {
                      _orderStatusQuickFilter =
                          _OrderStatusQuickFilter.returnedOrCanceled;
                    });
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            // ── Tabelle
            Expanded(
              child: sorted.isEmpty
                  ? const Center(child: Text('Keine Bestellungen vorhanden.'))
                  : flutter_material.Material(
                      type: flutter_material.MaterialType.transparency,
                      child: DataTable2(
                        showCheckboxColumn: false,
                        sortColumnIndex: _orderSortColumnIndex,
                        sortAscending: _orderSortAscending,
                        scrollController: _ordersVerticalController,
                        horizontalScrollController: _ordersHorizontalController,
                        isVerticalScrollBarVisible: true,
                        isHorizontalScrollBarVisible: true,
                        fixedTopRows: 1,
                        fixedLeftColumns: 3,
                        headingRowHeight: 64,
                        headingRowColor: WidgetStateProperty.resolveWith(
                          (_) => Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHighest,
                        ),
                        headingTextStyle: Theme.of(context).textTheme.labelLarge
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                        border: TableBorder(
                          horizontalInside: BorderSide(
                            color: Theme.of(context).dividerColor,
                            width: 0.6,
                          ),
                        ),
                        minWidth: showNetEurColumn ? 3550 : 3400,
                        columns: [
                        DataColumn2(
                          label: const Text('Auftrags-ID'),
                          onSort: _onOrderSort,
                          fixedWidth: 150,
                        ),
                        DataColumn2(
                          label: const Text('Kunde'),
                          onSort: _onOrderSort,
                          size: ColumnSize.L,
                        ),
                        DataColumn2(
                          label: const Text('Endkunde'),
                          onSort: _onOrderSort,
                          size: ColumnSize.L,
                        ),
                        const DataColumn2(label: Text('Map'), fixedWidth: 90),
                        DataColumn2(
                          label: const Text('Trade Show'),
                          onSort: _onOrderSort,
                          fixedWidth: 180,
                        ),
                        DataColumn2(
                          label: const Text('Putt'),
                          onSort: _onOrderSort,
                          fixedWidth: 100,
                        ),
                        DataColumn2(
                          label: const Text('Währung'),
                          onSort: _onOrderSort,
                          fixedWidth: 165,
                        ),
                        DataColumn2(
                          label: const Text('Netto'),
                          numeric: true,
                          onSort: _onOrderSort,
                          fixedWidth: 130,
                        ),
                        if (showNetEurColumn)
                          const DataColumn2(
                            label: Text('Netto (EUR)'),
                            numeric: true,
                            fixedWidth: 145,
                          ),
                        DataColumn2(
                          label: const Text('MwSt'),
                          numeric: true,
                          onSort: _onOrderSort,
                          fixedWidth: 130,
                        ),
                        DataColumn2(
                          label: const Text('Brutto'),
                          numeric: true,
                          onSort: _onOrderSort,
                          fixedWidth: 130,
                        ),
                        DataColumn2(
                          label: const Text('Gesamtgewicht in g'),
                          numeric: true,
                          onSort: _onOrderSort,
                          fixedWidth: 215,
                        ),
                        DataColumn2(
                          label: const Text('Versand'),
                          numeric: true,
                          onSort: _onOrderSort,
                          fixedWidth: 145,
                        ),
                        DataColumn2(
                          label: const Text('Trackingcode'),
                          onSort: _onOrderSort,
                          fixedWidth: 240,
                        ),
                        DataColumn2(
                          label: const Text('Zahlart (Plan -> Ist)'),
                          onSort: _onOrderSort,
                          fixedWidth: 255,
                        ),
                        DataColumn2(
                          label: const Text('PayPal-Gebühr'),
                          numeric: true,
                          onSort: _onOrderSort,
                          fixedWidth: 190,
                        ),
                        DataColumn2(
                          label: const Text(
                            'Gesamt-\npreis',
                            textAlign: TextAlign.center,
                          ),
                          numeric: true,
                          onSort: _onOrderSort,
                          fixedWidth: 190,
                        ),
                        DataColumn2(
                          label: const Text('Bezahlt-Datum'),
                          onSort: _onOrderSort,
                          fixedWidth: 205,
                        ),
                        DataColumn2(
                          label: const Text('Versand-Datum'),
                          onSort: _onOrderSort,
                          fixedWidth: 205,
                        ),
                        const DataColumn2(
                          label: Text('Nachlieferung'),
                          fixedWidth: 175,
                        ),
                        const DataColumn2(
                          label: Text('Status'),
                          fixedWidth: 160,
                        ),
                        ],
                        rows: sorted
                          .map((order) {
                            final selected = order.oId == _selectedOrderId;
                            final hasDeliveryDate = order.oDelivery
                                .trim()
                                .isNotEmpty;
                            final hasPayDate = order.oPayDate.trim().isNotEmpty;
                            final hasPendingBackorder = _hasPendingBackorder(
                              order,
                            );
                            Future<void> handleSelectOrder() async {
                              setState(() => _selectedOrderId = order.oId);
                              await _loadItemsForSelected();
                            }

                            Future<void> handleOpenEdit() async {
                              await handleSelectOrder();
                              if (!mounted) return;
                              await _showOrderForm(initialValue: order);
                            }

                            return DataRow(
                              selected: selected,
                              onSelectChanged: (isSelected) async {
                                if (isSelected != true) {
                                  return;
                                }
                                await handleSelectOrder();
                              },
                              cells: [
                                DataCell(
                                  Text(order.oId),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                _singleLineCell(
                                  _customerName(order.oCustomerId),
                                  tooltip: _customerName(order.oCustomerId),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                _singleLineCell(
                                  _endCustomerLabel(order),
                                  tooltip: _endCustomerLabel(order),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                DataCell(
                                  Builder(
                                    builder: (cellContext) {
                                      final hasCoords =
                                          !(order.oDeliveryLat == 0 &&
                                              order.oDeliveryLon == 0) &&
                                          !order.oDeliveryLat.isNaN &&
                                          !order.oDeliveryLon.isNaN;
                                      return Tooltip(
                                        message: hasCoords
                                            ? 'Lieferadresse auf Karte anzeigen'
                                            : 'Keine Koordinaten vorhanden',
                                        child: IconButton(
                                          onPressed: hasCoords
                                              ? () =>
                                                    _showOrderDeliveryMapDialog(
                                                      order,
                                                    )
                                              : null,
                                          icon: Icon(
                                            Icons.location_on_outlined,
                                            color: hasCoords
                                                ? Theme.of(
                                                    cellContext,
                                                  ).colorScheme.primary
                                                : Theme.of(
                                                    cellContext,
                                                  ).disabledColor,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    order.oTradeShow.trim().isEmpty
                                        ? '-'
                                        : order.oTradeShow,
                                  ),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                DataCell(
                                  Text(_puttLabel(order.oPutt)),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                _currencyCell(
                                  order,
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                _numericCell(
                                  _formatDecimal(order.oValueGoods, 2),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                if (showNetEurColumn)
                                  _numericCell(
                                    _formatOrderNetValueEur(order),
                                    onTap: () => handleSelectOrder(),
                                    onDoubleTap: () => handleOpenEdit(),
                                  ),
                                _numericCell(
                                  _formatDecimal(order.oVat, 2),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                _numericCell(
                                  _formatDecimal(
                                    order.oValueGoods + order.oVat,
                                    2,
                                  ),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                _numericCell(
                                  _formatDecimal(order.oTotalWeight, 1),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                _numericCell(
                                  _formatDecimal(order.oShipping, 2),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                DataCell(
                                  _buildTrackingCodeCell(order.oTrackingCode),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                DataCell(
                                  Row(
                                    children: [
                                      if (_hasPaymentOverride(order)) ...[
                                        Icon(
                                          Icons.swap_horiz,
                                          size: 16,
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.primary,
                                        ),
                                        const SizedBox(width: 6),
                                      ],
                                      Expanded(
                                        child: Text(
                                          _paymentDisplayLabel(order),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: _hasPaymentOverride(order)
                                              ? TextStyle(
                                                  color: Theme.of(
                                                    context,
                                                  ).colorScheme.primary,
                                                  fontWeight: FontWeight.w700,
                                                )
                                              : null,
                                        ),
                                      ),
                                    ],
                                  ),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                _numericCell(
                                  _formatDecimal(order.oPaypalFee, 2),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                _numericCell(
                                  _formatDecimal(order.oTotalPrice, 2),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                _singleLineCell(
                                  _formatDate(order.oPayDate),
                                  style: TextStyle(
                                    color: hasDeliveryDate
                                        ? Colors.black
                                        : Colors.green,
                                  ),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                _singleLineCell(
                                  _formatDate(order.oDelivery),
                                  style: TextStyle(
                                    color: hasPayDate
                                        ? Colors.black
                                        : Colors.red,
                                  ),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                DataCell(
                                  Row(
                                    children: [
                                      if (hasPendingBackorder) ...[
                                        Icon(
                                          Icons.local_shipping_outlined,
                                          size: 16,
                                          color: Colors.orange.shade700,
                                        ),
                                        const SizedBox(width: 6),
                                      ],
                                      Expanded(
                                        child: Text(
                                          hasPendingBackorder ? 'Offen' : '-',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: hasPendingBackorder
                                              ? TextStyle(
                                                  color: Colors.orange.shade800,
                                                  fontWeight: FontWeight.w700,
                                                )
                                              : null,
                                        ),
                                      ),
                                    ],
                                  ),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                                DataCell(
                                  Row(
                                    children: [
                                      if (_isReturnedCancelled(order) ||
                                          order.oCanceled != 0) ...[
                                        Icon(
                                          _isReturnedCancelled(order)
                                              ? Icons.assignment_return_outlined
                                              : Icons.cancel_outlined,
                                          size: 16,
                                          color: _isReturnedCancelled(order)
                                              ? Colors.deepOrange
                                              : Colors.red,
                                        ),
                                        const SizedBox(width: 6),
                                      ],
                                      Expanded(
                                        child: Text(
                                          _orderLifecycleStatusLabel(order),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  onTap: () => handleSelectOrder(),
                                  onDoubleTap: () => handleOpenEdit(),
                                ),
                              ],
                            );
                          })
                          .toList(growable: false),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemsTable() {
    final order = _selectedOrder;

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  order == null
                      ? 'Positionen (kein Auftrag ausgewählt)'
                      : 'Positionen zu ${order.oId} • ${_customerName(order.oCustomerId)} (${_items.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                FilledButton.icon(
                  onPressed: order == null
                      ? null
                      : () => _showItemOrderedForm(),
                  icon: const Icon(Icons.add),
                  label: const Text('Neu'),
                ),
                OutlinedButton.icon(
                  onPressed: order == null || _selectedItemOrdered == null
                      ? null
                      : () => _showItemOrderedForm(
                          initialValue: _selectedItemOrdered,
                        ),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Bearbeiten'),
                ),
                OutlinedButton.icon(
                  onPressed: order == null || _selectedItemOrdered == null
                      ? null
                      : _deleteSelectedItemOrdered,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Löschen'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: order == null
                  ? const Center(
                      child: Text('Bitte oben einen Auftrag auswählen.'),
                    )
                  : _items.isEmpty
                  ? const Center(child: Text('Keine Positionen vorhanden.'))
                  : flutter_material.Material(
                      type: flutter_material.MaterialType.transparency,
                      child: DataTable2(
                        showCheckboxColumn: false,
                        scrollController: _itemsVerticalController,
                        horizontalScrollController: _itemsHorizontalController,
                        isVerticalScrollBarVisible: true,
                        isHorizontalScrollBarVisible: true,
                        fixedTopRows: 1,
                        columnSpacing: 10,
                        horizontalMargin: 8,
                        headingRowHeight: 56,
                        headingRowColor: WidgetStateProperty.resolveWith(
                          (_) => Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHighest,
                        ),
                        headingTextStyle: Theme.of(context).textTheme.labelLarge
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                        border: TableBorder(
                          horizontalInside: BorderSide(
                            color: Theme.of(context).dividerColor,
                            width: 0.6,
                          ),
                        ),
                        minWidth: 2000,
                        columns: [
                        const DataColumn2(
                          label: Tooltip(
                            message: 'Position auswählen',
                            child: Icon(Icons.check_box_outlined, size: 18),
                          ),
                          fixedWidth: 56,
                        ),
                        DataColumn2(label: Text('Pos.'), fixedWidth: 50),
                        DataColumn2(label: Text('Artikel-ID'), fixedWidth: 84),
                        DataColumn2(
                          label: Text('Bezeichnung'),
                          size: ColumnSize.S,
                        ),
                        DataColumn2(
                          label: Text('Beschreibung'),
                          size: ColumnSize.L,
                        ),
                        DataColumn2(label: Text('Bild'), fixedWidth: 84),
                        DataColumn2(label: Text('HTS Code'), fixedWidth: 126),
                        DataColumn2(
                          label: Text('Menge'),
                          numeric: true,
                          fixedWidth: 108,
                        ),
                        DataColumn2(
                          label: Text('Gewicht\nin g'),
                          numeric: true,
                          fixedWidth: 120,
                        ),
                        DataColumn2(
                          label: Text('Gesamtgewicht\nin g'),
                          numeric: true,
                          fixedWidth: 170,
                        ),
                        DataColumn2(
                          label: Text('Einzelpreis'),
                          numeric: true,
                          fixedWidth: 136,
                        ),
                        DataColumn2(
                          label: Text('Rabatt %'),
                          numeric: true,
                          fixedWidth: 96,
                        ),
                        DataColumn2(
                          label: Text(
                            'Gesamt-\npreis',
                            textAlign: TextAlign.center,
                          ),
                          numeric: true,
                          fixedWidth: 122,
                        ),
                        DataColumn2(label: Text('Farbe'), fixedWidth: 100),
                        DataColumn2(label: Text('Retoure'), fixedWidth: 96),
                        DataColumn2(
                          label: Text('Nachlieferung'),
                          fixedWidth: 138,
                        ),
                        ],
                        rows: _items
                          .map((item) {
                            final itemSelectionKey = _itemSelectionKey(item);
                            final isSelected =
                                itemSelectionKey == _selectedItemOrderedKey;
                            final description = _positionDescription(
                              item,
                              order.oLanguage,
                            );
                            void handleOpenEdit() {
                              setState(
                                () =>
                                    _selectedItemOrderedKey = itemSelectionKey,
                              );
                              _showItemOrderedForm(initialValue: item);
                            }

                            void handleSelectItem() {
                              setState(() {
                                _selectedItemOrderedKey = itemSelectionKey;
                              });
                            }

                            return DataRow(
                              selected: isSelected,
                              onSelectChanged: (isSelected) {
                                setState(
                                  () => _selectedItemOrderedKey =
                                      resolveNextItemSelectionKey(
                                        currentSelectionKey:
                                            _selectedItemOrderedKey ??
                                            itemSelectionKey,
                                        rowSelectionKey: itemSelectionKey,
                                        isSelected: isSelected,
                                      ),
                                );
                              },
                              cells: [
                                DataCell(
                                  Checkbox(
                                    value: isSelected,
                                    visualDensity: VisualDensity.compact,
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    onChanged: (_) => handleSelectItem(),
                                  ),
                                  onTap: handleSelectItem,
                                ),
                                _numericCell(
                                  item.ioPos.toString().padLeft(2, '0'),
                                  onTap: handleSelectItem,
                                  onDoubleTap: handleOpenEdit,
                                ),
                                _numericCell(
                                  item.ioItemId.toString(),
                                  onTap: handleSelectItem,
                                  onDoubleTap: handleOpenEdit,
                                ),
                                _singleLineCell(
                                  item.ioIdi,
                                  tooltip: item.ioIdi,
                                  onTap: handleSelectItem,
                                  onDoubleTap: handleOpenEdit,
                                ),
                                DataCell(
                                  Tooltip(
                                    message: 'Klicken zum Vergroessern',
                                    child: Text(
                                      description,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  onTap: () {
                                    handleSelectItem();
                                    _showPositionDescriptionDialog(description);
                                  },
                                  onDoubleTap: handleOpenEdit,
                                ),
                                DataCell(
                                  _buildOrderedItemImageCell(item.ioPhoto),
                                  onTap: handleSelectItem,
                                  onDoubleTap: handleOpenEdit,
                                ),
                                _htsLinkCell(
                                  item.ioHts,
                                  onTap: handleSelectItem,
                                  onDoubleTap: handleOpenEdit,
                                ),
                                _numericCell(
                                  item.ioQuantity.toString(),
                                  onTap: handleSelectItem,
                                  onDoubleTap: handleOpenEdit,
                                ),
                                _selectableNumericCell(
                                  _formatDecimal(item.ioItemWeight, 1),
                                ),
                                _numericCell(
                                  _formatDecimal(item.ioTotalWeight, 1),
                                  onTap: handleSelectItem,
                                  onDoubleTap: handleOpenEdit,
                                ),
                                _selectableNumericCell(
                                  _formatDecimal(item.ioUnitPrice, 2),
                                ),
                                _numericCell(
                                  _formatDecimal(item.ioDiscount, 2),
                                  onTap: handleSelectItem,
                                  onDoubleTap: handleOpenEdit,
                                ),
                                _numericCell(
                                  _formatDecimal(item.ioTotalPrice, 2),
                                  onTap: handleSelectItem,
                                  onDoubleTap: handleOpenEdit,
                                ),
                                DataCell(
                                  Text(item.ioColor),
                                  onTap: handleSelectItem,
                                  onDoubleTap: handleOpenEdit,
                                ),
                                DataCell(
                                  Center(
                                    child: _isItemReturned(item)
                                        ? Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.assignment_returned,
                                                size: 18,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .primary,
                                              ),
                                              Text(
                                                item.ioReturnedDate.trim().isEmpty
                                                    ? '-'
                                                    : item.ioReturnedDate,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .labelSmall,
                                              ),
                                            ],
                                          )
                                        : Icon(
                                            Icons.remove,
                                            size: 18,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                  ),
                                  onTap: handleSelectItem,
                                  onDoubleTap: handleOpenEdit,
                                ),
                                DataCell(
                                  Center(
                                    child: _buildBackorderStatusCell(item),
                                  ),
                                  onTap: handleSelectItem,
                                  onDoubleTap: handleOpenEdit,
                                ),
                              ],
                            );
                          })
                          .toList(growable: false),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
