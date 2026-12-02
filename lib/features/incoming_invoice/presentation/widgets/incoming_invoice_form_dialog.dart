import 'package:material_ui/material_ui.dart';

import '../../domain/incoming_invoice_row.dart';

enum _CalculationBasis { gross, net }

class IncomingInvoiceFormDialog extends StatefulWidget {
  const IncomingInvoiceFormDialog({
    super.key,
    required this.nextId,
    required this.nameOptions,
    required this.usageOptions,
    required this.kat1Options,
    required this.kat2Options,
    required this.countryOptions,
    this.initialValue,
    this.useNextId = false,
    this.title,
  });

  final int nextId;
  final List<String> nameOptions;
  final List<String> usageOptions;
  final List<String> kat1Options;
  final List<String> kat2Options;
  final List<String> countryOptions;
  final IncomingInvoiceRow? initialValue;
  final bool useNextId;
  final String? title;

  @override
  State<IncomingInvoiceFormDialog> createState() =>
      _IncomingInvoiceFormDialogState();
}

class _IncomingInvoiceFormDialogState extends State<IncomingInvoiceFormDialog> {
  static const int _dropdownOptionLimit = 200;
  final _formKey = GlobalKey<FormState>();
  final _dateFocusNode = FocusNode();

  late final TextEditingController _dateController;
  late final TextEditingController _grossController;
  late final TextEditingController _vatRateController;
  late final TextEditingController _netController;
  late final TextEditingController _vatController;

  late List<String> _nameOptions;
  late List<String> _usageOptions;
  late List<String> _kat1Options;
  late List<String> _kat2Options;
  late List<String> _countryOptions;

  late String _nameValue;
  late String _usageValue;
  late String _kat1Value;
  late String _kat2Value;
  late String _countryValue;
  _CalculationBasis _lastCalculationBasis = _CalculationBasis.gross;
  bool _isAutoUpdatingAmounts = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialValue;
    final kat2DefaultValue = '-';
    _nameOptions = _withInitial(widget.nameOptions, initial?.riName);
    _usageOptions = _withInitial(widget.usageOptions, initial?.riUsage);
    _kat1Options = _withInitial(widget.kat1Options, initial?.riKat1);
    _kat2Options = _withInitial(
      widget.kat2Options,
      initial?.riKat2,
      defaultValue: kat2DefaultValue,
    );
    _countryOptions = _withInitial(
      widget.countryOptions,
      initial?.riCountry,
      defaultValue: '-',
    );

    _nameValue = _selectInitial(initial?.riName, _nameOptions);
    _usageValue = _selectInitial(initial?.riUsage, _usageOptions);
    _kat1Value = _selectInitial(initial?.riKat1, _kat1Options);
    _kat2Value = _selectInitial(
      initial?.riKat2,
      _kat2Options,
      fallbackValue: initial == null ? kat2DefaultValue : null,
    );
    _countryValue = _selectInitial(
      initial?.riCountry,
      _countryOptions,
      fallbackValue: '-',
    );

    _dateController = TextEditingController(
      text: initial?.riDate.isNotEmpty == true
          ? initial!.riDate
          : _todayIsoDate(),
    );
    _grossController = TextEditingController(
      text: _decimalText(initial?.riGross),
    );
    _vatRateController = TextEditingController(
      text: _decimalText(initial?.riVatRate ?? 19),
    );
    _netController = TextEditingController(text: _decimalText(initial?.riNet));
    _vatController = TextEditingController(text: _decimalText(initial?.riVat));
    if ((initial?.riNet ?? 0) != 0 && (initial?.riGross ?? 0) == 0) {
      _lastCalculationBasis = _CalculationBasis.net;
    }
    _grossController.addListener(_onGrossChanged);
    _netController.addListener(_onNetChanged);
    _vatRateController.addListener(_onVatRateChanged);
    _vatController.addListener(_onVatChanged);
    _dateFocusNode.addListener(_normalizeDateOnBlur);
    _recalculateAmounts();
  }

  @override
  void dispose() {
    _dateFocusNode.dispose();
    _dateController.dispose();
    _grossController.dispose();
    _vatRateController.dispose();
    _netController.dispose();
    _vatController.dispose();
    super.dispose();
  }

  static String _todayIsoDate() {
    final now = DateTime.now();
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    return '${now.year}-$month-$day';
  }

  static String _decimalText(double? value) {
    if (value == null) {
      return '';
    }
    return value.toStringAsFixed(2).replaceAll('.', ',');
  }

  static List<String> _withInitial(
    List<String> options,
    String? initial, {
    String? defaultValue,
  }) {
    final normalizedInitial = initial?.trim() ?? '';
    final set = <String>{
      for (final value in options)
        if (value.trim().isNotEmpty) value.trim(),
    };
    final normalizedDefault = defaultValue?.trim() ?? '';
    if (normalizedDefault.isNotEmpty) {
      set.add(normalizedDefault);
    }
    if (normalizedInitial.isNotEmpty) {
      set.add(normalizedInitial);
    }
    final result = set.toList(growable: true);
    result.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return result;
  }

  static String _selectInitial(
    String? initial,
    List<String> options, {
    String? fallbackValue,
  }) {
    final value = initial?.trim() ?? '';
    if (value.isNotEmpty) {
      return value;
    }
    final normalizedFallback = fallbackValue?.trim() ?? '';
    if (normalizedFallback.isNotEmpty) {
      return normalizedFallback;
    }
    if (options.isNotEmpty) {
      return options.first;
    }
    return '';
  }

  void _onGrossChanged() {
    if (_isAutoUpdatingAmounts) {
      return;
    }
    if (mounted) {
      setState(() {
        _lastCalculationBasis = _CalculationBasis.gross;
      });
    } else {
      _lastCalculationBasis = _CalculationBasis.gross;
    }
    _recalculateAmounts();
  }

  void _onNetChanged() {
    if (_isAutoUpdatingAmounts) {
      return;
    }
    if (mounted) {
      setState(() {
        _lastCalculationBasis = _CalculationBasis.net;
      });
    } else {
      _lastCalculationBasis = _CalculationBasis.net;
    }
    _recalculateAmounts();
  }

  void _onVatRateChanged() {
    if (_isAutoUpdatingAmounts) {
      return;
    }
    _recalculateAmounts();
  }

  void _onVatChanged() {
    if (_isAutoUpdatingAmounts) {
      return;
    }
    final vat = _parseDouble(_vatController.text);
    final gross = _parseDouble(_grossController.text);
    final net = _parseDouble(_netController.text);

    _isAutoUpdatingAmounts = true;
    try {
      if (_lastCalculationBasis == _CalculationBasis.net) {
        _grossController.text = (net + vat)
            .toStringAsFixed(2)
            .replaceAll('.', ',');
      } else {
        _netController.text = (gross - vat)
            .toStringAsFixed(2)
            .replaceAll('.', ',');
      }
    } finally {
      _isAutoUpdatingAmounts = false;
    }
  }

  void _recalculateAmounts() {
    final vatRate = _parseDouble(_vatRateController.text);
    final divisor = 1 + (vatRate / 100);
    final grossInput = _parseDouble(_grossController.text);
    final netInput = _parseDouble(_netController.text);
    late final double gross;
    late final double net;

    if (_lastCalculationBasis == _CalculationBasis.net) {
      net = netInput;
      gross = net * divisor;
    } else {
      gross = grossInput;
      net = divisor == 0 ? 0 : gross / divisor;
    }
    final vat = gross - net;

    _isAutoUpdatingAmounts = true;
    try {
      if (_lastCalculationBasis == _CalculationBasis.net) {
        _grossController.text = gross.toStringAsFixed(2).replaceAll('.', ',');
      } else {
        _netController.text = net.toStringAsFixed(2).replaceAll('.', ',');
      }
      _vatController.text = vat.toStringAsFixed(2).replaceAll('.', ',');
    } finally {
      _isAutoUpdatingAmounts = false;
    }
  }

  double _parseDouble(String value) {
    final normalized = value.trim().replaceAll(',', '.');
    return double.tryParse(normalized) ?? 0;
  }

  void _normalizeDateOnBlur() {
    if (_dateFocusNode.hasFocus) {
      return;
    }

    final normalized = _normalizeDateForSave(_dateController.text);
    if (_dateController.text == normalized) {
      return;
    }

    _dateController.value = TextEditingValue(
      text: normalized,
      selection: TextSelection.collapsed(offset: normalized.length),
    );
  }

  String? _validateDate(String? value) {
    final dateText = value?.trim() ?? '';
    if (dateText.isEmpty) {
      return 'Datum ist erforderlich';
    }
    if (_parseSupportedDate(dateText) == null) {
      return 'Datum muss im Format JJJJ-MM-TT oder TT.MM.JJJJ sein';
    }
    return null;
  }

  DateTime? _parseSupportedDate(String dateText) {
    final isoParsed = DateTime.tryParse(dateText);
    if (isoParsed != null) {
      return isoParsed;
    }

    final deMatch = RegExp(r'^(\d{2})\.(\d{2})\.(\d{4})$').firstMatch(dateText);
    if (deMatch == null) {
      return null;
    }
    final day = int.parse(deMatch.group(1)!);
    final month = int.parse(deMatch.group(2)!);
    final year = int.parse(deMatch.group(3)!);
    final parsed = DateTime(year, month, day);
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      return null;
    }
    return parsed;
  }

  String _normalizeDateForSave(String dateText) {
    final parsed = _parseSupportedDate(dateText);
    if (parsed == null) {
      return dateText;
    }
    final month = parsed.month.toString().padLeft(2, '0');
    final day = parsed.day.toString().padLeft(2, '0');
    return '${parsed.year}-$month-$day';
  }

  String? _validateRequiredSelection(String value, String label) {
    if (value.trim().isEmpty) {
      return '$label ist erforderlich';
    }
    return null;
  }

  String get _calculationHintText {
    if (_lastCalculationBasis == _CalculationBasis.net) {
      return 'Aktive Basis: Netto → Brutto und MwSt werden berechnet';
    }
    return 'Aktive Basis: Brutto → Netto und MwSt werden berechnet';
  }

  String get _grossLabel {
    return _lastCalculationBasis == _CalculationBasis.gross
        ? 'Brutto (aktiv)'
        : 'Brutto';
  }

  String get _netLabel {
    return _lastCalculationBasis == _CalculationBasis.net
        ? 'Netto (aktiv)'
        : 'Netto';
  }

  Future<String?> _promptNewCategoryValue(String label) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text('Neuen $label-Begriff hinzufügen'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: label,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) {
              final value = controller.text.trim();
              if (value.isEmpty) {
                return;
              }
              Navigator.of(dialogContext).pop(value);
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () {
                final value = controller.text.trim();
                if (value.isEmpty) {
                  return;
                }
                Navigator.of(dialogContext).pop(value);
              },
              child: const Text('Hinzufügen'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    return result?.trim().isEmpty == true ? null : result?.trim();
  }

  Future<void> _addCategoryOption({
    required String label,
    required List<String> options,
    required ValueChanged<String> onChanged,
  }) async {
    final newValue = await _promptNewCategoryValue(label);
    if (newValue == null || newValue.isEmpty) {
      return;
    }

    String selectedValue = newValue;
    for (final option in options) {
      if (option.toLowerCase() == newValue.toLowerCase()) {
        selectedValue = option;
        break;
      }
    }

    setState(() {
      final exists = options.any(
        (option) => option.toLowerCase() == selectedValue.toLowerCase(),
      );
      if (!exists) {
        options.add(selectedValue);
        options.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      }
      onChanged(selectedValue);
    });
  }

  Widget _dropdownField({
    required String label,
    required List<String> options,
    required String currentValue,
    required ValueChanged<String> onChanged,
    bool allowCustomValue = false,
    Future<void> Function()? onAddCustomValue,
  }) {
    if (allowCustomValue && onAddCustomValue != null) {
      if (options.isEmpty || options.length > _dropdownOptionLimit) {
        final helperText = options.length > _dropdownOptionLimit
            ? 'Viele vorhandene Werte (${options.length}) – freie Eingabe aktiv'
            : null;
        return TextFormField(
          initialValue: currentValue,
          decoration: InputDecoration(
            labelText: '$label (neu)',
            helperText: helperText,
            border: const OutlineInputBorder(),
          ),
          onChanged: onChanged,
          validator: (value) => _validateRequiredSelection(value ?? '', label),
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            initialValue: currentValue.isEmpty ? null : currentValue,
            decoration: InputDecoration(
              labelText: label,
              border: const OutlineInputBorder(),
            ),
            isExpanded: true,
            items: options
                .map(
                  (option) => DropdownMenuItem<String>(
                    value: option,
                    child: Text(option),
                  ),
                )
                .toList(growable: false),
            onChanged: (value) {
              if (value == null) {
                return;
              }
              onChanged(value);
            },
            validator: (value) =>
                _validateRequiredSelection(value ?? '', label),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onAddCustomValue,
              icon: const Icon(Icons.add),
              label: Text('Neuen $label-Begriff hinzufügen'),
            ),
          ),
        ],
      );
    }

    if (allowCustomValue) {
      return TextFormField(
        initialValue: currentValue,
        decoration: InputDecoration(
          labelText: '$label (frei editierbar)',
          border: const OutlineInputBorder(),
        ),
        onChanged: onChanged,
        validator: (value) => _validateRequiredSelection(value ?? '', label),
      );
    }

    if (options.isEmpty || options.length > _dropdownOptionLimit) {
      final helperText = options.length > _dropdownOptionLimit
          ? 'Viele vorhandene Werte (${options.length}) – freie Eingabe aktiv'
          : null;
      return TextFormField(
        initialValue: currentValue,
        decoration: InputDecoration(
          labelText: '$label (neu)',
          helperText: helperText,
          border: const OutlineInputBorder(),
        ),
        onChanged: onChanged,
        validator: (value) => _validateRequiredSelection(value ?? '', label),
      );
    }

    return DropdownButtonFormField<String>(
      initialValue: currentValue.isEmpty ? null : currentValue,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      isExpanded: true,
      items: options
          .map(
            (option) =>
                DropdownMenuItem<String>(value: option, child: Text(option)),
          )
          .toList(growable: false),
      onChanged: (value) {
        if (value == null) {
          return;
        }
        onChanged(value);
      },
      validator: (value) => _validateRequiredSelection(value ?? '', label),
    );
  }

  void _save() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final gross = _parseDouble(_grossController.text);
    final vatRate = _parseDouble(_vatRateController.text);
    final net = _parseDouble(_netController.text);
    final vat = _parseDouble(_vatController.text);

    Navigator.of(context).pop(
      IncomingInvoiceRow(
        riId: widget.useNextId
            ? widget.nextId
            : (widget.initialValue?.riId ?? widget.nextId),
        riDate: _normalizeDateForSave(_dateController.text.trim()),
        riName: _nameValue.trim(),
        riUsage: _usageValue.trim(),
        riKat1: _kat1Value.trim(),
        riKat2: _kat2Value.trim(),
        riCountry: _countryValue.trim(),
        riGross: gross,
        riVatRate: vatRate,
        riNet: net,
        riVat: vat,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.title ??
            ((widget.initialValue == null || widget.useNextId)
                ? 'Rechnungseingang anlegen'
                : 'Rechnungseingang bearbeiten'),
      ),
      content: SizedBox(
        width: 560,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _dateController,
                  focusNode: _dateFocusNode,
                  decoration: const InputDecoration(
                    labelText: 'Datum',
                    hintText: 'JJJJ-MM-TT oder TT.MM.JJJJ',
                    border: OutlineInputBorder(),
                  ),
                  validator: _validateDate,
                ),
                const SizedBox(height: 12),
                _dropdownField(
                  label: 'Name',
                  options: _nameOptions,
                  currentValue: _nameValue,
                  onChanged: (value) => _nameValue = value,
                ),
                const SizedBox(height: 12),
                _dropdownField(
                  label: 'Verwendung',
                  options: _usageOptions,
                  currentValue: _usageValue,
                  onChanged: (value) => _usageValue = value,
                ),
                const SizedBox(height: 12),
                _dropdownField(
                  label: 'Kat1',
                  options: _kat1Options,
                  currentValue: _kat1Value,
                  onChanged: (value) => _kat1Value = value,
                  allowCustomValue: true,
                  onAddCustomValue: () => _addCategoryOption(
                    label: 'Kat1',
                    options: _kat1Options,
                    onChanged: (value) => _kat1Value = value,
                  ),
                ),
                const SizedBox(height: 12),
                _dropdownField(
                  label: 'Kat2',
                  options: _kat2Options,
                  currentValue: _kat2Value,
                  onChanged: (value) => _kat2Value = value,
                  allowCustomValue: true,
                  onAddCustomValue: () => _addCategoryOption(
                    label: 'Kat2',
                    options: _kat2Options,
                    onChanged: (value) => _kat2Value = value,
                  ),
                ),
                const SizedBox(height: 12),
                _dropdownField(
                  label: 'Land',
                  options: _countryOptions,
                  currentValue: _countryValue,
                  onChanged: (value) => _countryValue = value,
                  allowCustomValue: true,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _grossController,
                  decoration: InputDecoration(
                    labelText: _grossLabel,
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _vatRateController,
                  decoration: const InputDecoration(
                    labelText: 'MwSt-Satz (%)',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.calculate_outlined,
                        size: 18,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _calculationHintText,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _netController,
                  decoration: InputDecoration(
                    labelText: _netLabel,
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _vatController,
                  decoration: const InputDecoration(
                    labelText: 'MwSt',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(onPressed: _save, child: const Text('Speichern')),
      ],
    );
  }
}
