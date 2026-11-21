import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';

import '../../customer/data/country_csv_service.dart';
import '../../customer/data/customer_csv_service.dart';
import '../../customer/data/customer_repository.dart';
import '../../customer/domain/country_tld.dart';
import '../../customer/domain/customer.dart';
import '../../customer/presentation/widgets/csv_import_preview_dialog.dart';
import '../../item/data/item_repository.dart';
import '../../item/domain/item_models.dart';

class ImportExportPage extends StatefulWidget {
  const ImportExportPage({super.key});

  @override
  State<ImportExportPage> createState() => _ImportExportPageState();
}

class _ImportExportPageState extends State<ImportExportPage> {
  final CustomerRepository _repository = const CustomerRepository();
  final CustomerCsvService _customerCsvService = CustomerCsvService();
  final CountryCsvService _countryCsvService = CountryCsvService();
  final ItemRepository _itemRepository = const ItemRepository();

  static final RegExp _validCountryCodePattern = RegExp(r'^[a-z]{2,}$');
  static const String _invoiceLastExportDirectoryKey =
      'invoice_last_export_directory';
  static const String _invoiceFallbackPdfExportSubfolder = 'pdf_exports';
  static const String _articleReportFieldSelectionPrefsKey =
      'analytics_article_report_field_selection';
  static const String _articleReportFieldFavoritesPrefsKey =
      'analytics_article_report_field_favorites';
  static const Set<String> _defaultArticleReportFieldSelection = {
    'ic_id',
    'ic_idi',
    'category',
    'ic_idv',
    'ic_price_net',
    'ic_archive',
  };

  bool _loading = false;
  Set<String> _articleReportFieldSelection = const {};
  List<_ArticleReportFieldFavorite> _articleReportFieldFavorites = const [];

  @override
  void initState() {
    super.initState();
    _loadArticleReportPreferences();
  }

  void _showFeedback(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<String?> _defaultPickerDirectory() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      if (await docs.exists()) {
        return docs.path;
      }
    } catch (_) {
      // Fallback to platform default dialog location.
    }
    return null;
  }

  Future<String> _resolveExportTargetPath({
    required String dialogTitle,
    required String fileName,
    required List<String> allowedExtensions,
  }) async {
    final fallbackPath = p.join(
      (await getApplicationDocumentsDirectory()).path,
      fileName,
    );

    if (!Platform.isMacOS) {
      return fallbackPath;
    }

    try {
      final initialDirectory = await _defaultPickerDirectory();
      final selectedPath = (await FilePicker.saveFile(
        dialogTitle: dialogTitle,
        fileName: fileName,
        bytes: Uint8List(0),
        initialDirectory: initialDirectory,
        type: FileType.custom,
        allowedExtensions: allowedExtensions,
      ))?.toFilePath();
      if (selectedPath == null || selectedPath.trim().isEmpty) {
        return fallbackPath;
      }
      return selectedPath;
    } on PlatformException catch (error) {
      if (error.code == 'ENTITLEMENT_REQUIRED_WRITE') {
        _showFeedback(
          'Speicherdialog nicht erlaubt. Datei wird im Dokumente-Ordner gespeichert.',
        );
        return fallbackPath;
      }
      rethrow;
    }
  }

  Future<String> _resolveInvoicePdfExportDirectory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedDirectory = prefs
          .getString(_invoiceLastExportDirectoryKey)
          ?.trim();
      if (savedDirectory != null && savedDirectory.isNotEmpty) {
        final directory = Directory(savedDirectory);
        if (await directory.exists()) {
          return savedDirectory;
        }
      }
    } catch (_) {
      // Ignore preference lookup and use fallback.
    }

    final docsDirectory = await getApplicationDocumentsDirectory();
    final fallbackDirectory = Directory(
      p.join(docsDirectory.path, _invoiceFallbackPdfExportSubfolder),
    );
    await fallbackDirectory.create(recursive: true);
    return fallbackDirectory.path;
  }

  List<_ArticleReportField> _articleReportFields() {
    return [
      _ArticleReportField(
        key: 'ic_id',
        label: 'Artikel-ID',
        value: (row) => row.icId.toString(),
      ),
      _ArticleReportField(
        key: 'ic_idi',
        label: 'Bezeichnung',
        value: (row) => row.icIdi,
      ),
      _ArticleReportField(
        key: 'category',
        label: 'Kategorie',
        value: (row) => row.category,
      ),
      _ArticleReportField(
        key: 'ic_ide',
        label: 'ic_ide',
        value: (row) => row.icIde,
      ),
      _ArticleReportField(
        key: 'ic_idv',
        label: 'Variante',
        value: (row) => row.icIdv,
      ),
      _ArticleReportField(
        key: 'ic_description_de_long',
        label: 'Beschreibung DE',
        value: (row) => row.icDescriptionDeLong,
      ),
      _ArticleReportField(
        key: 'ic_description_en_long',
        label: 'Beschreibung EN',
        value: (row) => row.icDescriptionEnLong,
      ),
      _ArticleReportField(
        key: 'ic_price_net',
        label: 'Nettopreis',
        value: (row) => row.icPriceNet.toStringAsFixed(2).replaceAll('.', ','),
      ),
      _ArticleReportField(
        key: 'ic_price_gross_19',
        label: 'Bruttopreis inkl. 19%',
        value: (row) =>
            (row.icPriceNet * 1.19).toStringAsFixed(2).replaceAll('.', ','),
      ),
      _ArticleReportField(
        key: 'ic_price_wholesale_net',
        label: 'Netto Haendlerpreis',
        value: (row) =>
            row.icPriceWholesaleNet.toStringAsFixed(2).replaceAll('.', ','),
      ),
      _ArticleReportField(
        key: 'ic_purchase_price_net',
        label: 'Netto Einkaufspreis',
        value: (row) =>
            row.icPurchasePriceNet.toStringAsFixed(2).replaceAll('.', ','),
      ),
      _ArticleReportField(
        key: 'ic_weight',
        label: 'Gewicht in g',
        value: (row) => row.icWeight.toStringAsFixed(1).replaceAll('.', ','),
      ),
      _ArticleReportField(
        key: 'ic_source_of_supply',
        label: 'Lieferquelle',
        value: (row) => row.icSourceOfSupply,
      ),
      _ArticleReportField(
        key: 'ic_hts',
        label: 'HTS Code',
        value: (row) => row.icHts,
      ),
      _ArticleReportField(
        key: 'ic_drawing',
        label: 'Zeichnung',
        value: (row) => row.icDrawing,
      ),
      _ArticleReportField(
        key: 'ic_image_path',
        label: 'Bildpfad',
        value: (row) => row.icImagePath,
      ),
      _ArticleReportField(
        key: 'ic_note',
        label: 'Notiz',
        value: (row) => row.icNote,
      ),
      _ArticleReportField(
        key: 'ic_stock',
        label: 'Bestand',
        value: (row) => row.icStock.toString(),
      ),
      _ArticleReportField(
        key: 'ic_ic',
        label: 'ZB Komponenten',
        value: (row) => row.icIc.toString(),
      ),
      _ArticleReportField(
        key: 'ic_archive',
        label: 'Archiviert',
        value: (row) => row.icArchive == 0 ? 'Nein' : 'Ja',
      ),
    ];
  }

  Set<String> _normalizeArticleReportFieldSelection(Iterable<String> keys) {
    final validKeys = _articleReportFields().map((field) => field.key).toSet();
    final normalized = keys.where(validKeys.contains).toSet();
    if (normalized.isNotEmpty) {
      return normalized;
    }
    return Set<String>.from(_defaultArticleReportFieldSelection);
  }

  Future<void> _loadArticleReportPreferences() async {
    final preferences = await SharedPreferences.getInstance();
    final selectedKeys =
        preferences.getStringList(_articleReportFieldSelectionPrefsKey) ??
        const <String>[];
    final favoritesRaw = preferences.getString(
      _articleReportFieldFavoritesPrefsKey,
    );

    List<_ArticleReportFieldFavorite> favorites = const [];
    if (favoritesRaw != null && favoritesRaw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(favoritesRaw);
        if (decoded is List) {
          favorites = decoded
              .whereType<Map<String, dynamic>>()
              .map(_ArticleReportFieldFavorite.fromMap)
              .where((favorite) => favorite.name.trim().isNotEmpty)
              .toList(growable: false);
        }
      } catch (_) {
        favorites = const [];
      }
    }

    if (!mounted) {
      return;
    }
    setState(() {
      _articleReportFieldSelection = _normalizeArticleReportFieldSelection(
        selectedKeys,
      );
      _articleReportFieldFavorites = favorites
          .map(
            (favorite) => favorite.copyWith(
              fieldKeys: _normalizeArticleReportFieldSelection(
                favorite.fieldKeys,
              ).toList(growable: false),
            ),
          )
          .where((favorite) => favorite.fieldKeys.isNotEmpty)
          .toList(growable: false);
    });
  }

  Future<void> _saveArticleReportFieldSelection(
    Set<String> selectedKeys,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setStringList(
      _articleReportFieldSelectionPrefsKey,
      selectedKeys.toList(growable: false),
    );
  }

  Future<void> _saveArticleReportFavorites(
    List<_ArticleReportFieldFavorite> favorites,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = jsonEncode(
      favorites.map((favorite) => favorite.toMap()).toList(growable: false),
    );
    await preferences.setString(_articleReportFieldFavoritesPrefsKey, encoded);
  }

  Future<String?> _promptArticleReportFavoriteName({
    String initialValue = '',
  }) async {
    final controller = TextEditingController(text: initialValue);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Favorit speichern'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Favoritenname',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    final trimmed = name?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  bool _matchesArticleReportVariantFilter(
    ItemCatalogueRow row,
    _ArticleReportVariantFilter filter,
  ) {
    final variant = row.icIdv.trim();
    switch (filter) {
      case _ArticleReportVariantFilter.all:
        return true;
      case _ArticleReportVariantFilter.withVariants:
        return variant.isNotEmpty && variant != '-';
      case _ArticleReportVariantFilter.withoutVariants:
        return variant.isEmpty || variant == '-';
    }
  }

  bool _matchesArticleReportArticleFilter(
    ItemCatalogueRow row,
    _ArticleReportArticleFilter filter,
  ) {
    switch (filter) {
      case _ArticleReportArticleFilter.all:
        return true;
      case _ArticleReportArticleFilter.zbOnly:
        return row.icIc != 0;
      case _ArticleReportArticleFilter.withoutZb:
        return row.icIc == 0;
    }
  }

  bool _matchesArticleReportArchiveFilter(
    ItemCatalogueRow row,
    _ArticleReportArchiveFilter filter,
  ) {
    switch (filter) {
      case _ArticleReportArchiveFilter.all:
        return true;
      case _ArticleReportArchiveFilter.activeOnly:
        return row.icArchive == 0;
      case _ArticleReportArchiveFilter.archivedOnly:
        return row.icArchive != 0;
    }
  }

  Future<void> _exportArticleCatalogueReportPdf() async {
    final fields = _articleReportFields();
    final fieldsByKey = {for (final field in fields) field.key: field};
    var selectedFieldKeys = _normalizeArticleReportFieldSelection(
      _articleReportFieldSelection,
    );
    var selectedVariantFilter = _ArticleReportVariantFilter.all;
    var selectedArticleFilter = _ArticleReportArticleFilter.all;
    var selectedArchiveFilter = _ArticleReportArchiveFilter.activeOnly;
    var selectedSortFieldKey = 'ic_id';
    var sortAscending = true;
    var favorites = List<_ArticleReportFieldFavorite>.from(
      _articleReportFieldFavorites,
    );
    String? selectedFavoriteName;

    final request = await showDialog<_ArticleReportRequest>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final orderedFields = fields
              .where((field) => selectedFieldKeys.contains(field.key))
              .toList(growable: false);

          return AlertDialog(
            title: const Text('Artikelkatalog Report (PDF)'),
            content: SizedBox(
              width: 720,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Filter',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<_ArticleReportVariantFilter>(
                      initialValue: selectedVariantFilter,
                      decoration: const InputDecoration(
                        labelText: 'Varianten',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: _ArticleReportVariantFilter.all,
                          child: Text('Alle Varianten'),
                        ),
                        DropdownMenuItem(
                          value: _ArticleReportVariantFilter.withVariants,
                          child: Text('Varianten'),
                        ),
                        DropdownMenuItem(
                          value: _ArticleReportVariantFilter.withoutVariants,
                          child: Text('Ohne Varianten'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == null) {
                          return;
                        }
                        setDialogState(() {
                          selectedVariantFilter = value;
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<_ArticleReportArticleFilter>(
                      initialValue: selectedArticleFilter,
                      decoration: const InputDecoration(
                        labelText: 'Artikeltyp',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: _ArticleReportArticleFilter.all,
                          child: Text('Alle Artikel'),
                        ),
                        DropdownMenuItem(
                          value: _ArticleReportArticleFilter.zbOnly,
                          child: Text('ZB-Komponenten'),
                        ),
                        DropdownMenuItem(
                          value: _ArticleReportArticleFilter.withoutZb,
                          child: Text('Ohne ZB-Komponenten'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == null) {
                          return;
                        }
                        setDialogState(() {
                          selectedArticleFilter = value;
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<_ArticleReportArchiveFilter>(
                      initialValue: selectedArchiveFilter,
                      decoration: const InputDecoration(
                        labelText: 'Archivstatus',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: _ArticleReportArchiveFilter.activeOnly,
                          child: Text('Aktive Artikel'),
                        ),
                        DropdownMenuItem(
                          value: _ArticleReportArchiveFilter.archivedOnly,
                          child: Text('Archivierte Artikel'),
                        ),
                        DropdownMenuItem(
                          value: _ArticleReportArchiveFilter.all,
                          child: Text('Alle'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == null) {
                          return;
                        }
                        setDialogState(() {
                          selectedArchiveFilter = value;
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Sortierung',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: selectedSortFieldKey,
                      decoration: const InputDecoration(
                        labelText: 'Sortierfeld',
                        border: OutlineInputBorder(),
                      ),
                      items: fields
                          .map(
                            (field) => DropdownMenuItem<String>(
                              value: field.key,
                              child: Text(field.label),
                            ),
                          )
                          .toList(growable: false),
                      onChanged: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return;
                        }
                        setDialogState(() {
                          selectedSortFieldKey = value;
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      value: sortAscending,
                      title: const Text('Aufsteigend sortieren'),
                      contentPadding: EdgeInsets.zero,
                      onChanged: (value) {
                        setDialogState(() {
                          sortAscending = value;
                        });
                      },
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Felder',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: selectedFavoriteName,
                      decoration: const InputDecoration(
                        labelText: 'Favorit laden',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem<String>(
                          value: null,
                          child: Text('Kein Favorit'),
                        ),
                        ...favorites.map(
                          (favorite) => DropdownMenuItem<String>(
                            value: favorite.name,
                            child: Text(favorite.name),
                          ),
                        ),
                      ],
                      onChanged: (value) {
                        setDialogState(() {
                          selectedFavoriteName = value;
                          final favorite = favorites
                              .where((entry) => entry.name == value)
                              .cast<_ArticleReportFieldFavorite?>()
                              .firstWhere(
                                (entry) => entry != null,
                                orElse: () => null,
                              );
                          if (favorite != null) {
                            selectedFieldKeys =
                                _normalizeArticleReportFieldSelection(
                                  favorite.fieldKeys,
                                );
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: selectedFieldKeys.isEmpty
                              ? null
                              : () async {
                                  final suggestedName =
                                      selectedFavoriteName ?? '';
                                  final favoriteName =
                                      await _promptArticleReportFavoriteName(
                                        initialValue: suggestedName,
                                      );
                                  if (favoriteName == null) {
                                    return;
                                  }
                                  final normalizedSelection = selectedFieldKeys
                                      .toList(growable: false);
                                  setDialogState(() {
                                    final existingIndex = favorites.indexWhere(
                                      (favorite) =>
                                          favorite.name.toLowerCase() ==
                                          favoriteName.toLowerCase(),
                                    );
                                    final newFavorite =
                                        _ArticleReportFieldFavorite(
                                          name: favoriteName,
                                          fieldKeys: normalizedSelection,
                                        );
                                    if (existingIndex >= 0) {
                                      favorites[existingIndex] = newFavorite;
                                    } else {
                                      favorites.add(newFavorite);
                                    }
                                    favorites.sort(
                                      (a, b) => a.name.toLowerCase().compareTo(
                                        b.name.toLowerCase(),
                                      ),
                                    );
                                    selectedFavoriteName = favoriteName;
                                  });
                                  if (!mounted) {
                                    return;
                                  }
                                  setState(() {
                                    _articleReportFieldFavorites =
                                        List<_ArticleReportFieldFavorite>.from(
                                          favorites,
                                        );
                                  });
                                  await _saveArticleReportFavorites(
                                    _articleReportFieldFavorites,
                                  );
                                },
                          icon: const Icon(Icons.star_border),
                          label: const Text('Als Favorit speichern'),
                        ),
                        OutlinedButton.icon(
                          onPressed: selectedFavoriteName == null
                              ? null
                              : () async {
                                  setDialogState(() {
                                    favorites.removeWhere(
                                      (favorite) =>
                                          favorite.name == selectedFavoriteName,
                                    );
                                    selectedFavoriteName = null;
                                  });
                                  if (!mounted) {
                                    return;
                                  }
                                  setState(() {
                                    _articleReportFieldFavorites =
                                        List<_ArticleReportFieldFavorite>.from(
                                          favorites,
                                        );
                                  });
                                  await _saveArticleReportFavorites(
                                    _articleReportFieldFavorites,
                                  );
                                },
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Favorit loeschen'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Ausgewaehlt: ${orderedFields.length} Felder',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 300),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(context).dividerColor,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: fields.length,
                        itemBuilder: (context, index) {
                          final field = fields[index];
                          final selected = selectedFieldKeys.contains(
                            field.key,
                          );
                          return CheckboxListTile(
                            dense: true,
                            value: selected,
                            title: Text(field.label),
                            subtitle: Text(field.key),
                            onChanged: (checked) {
                              setDialogState(() {
                                if (checked == true) {
                                  selectedFieldKeys.add(field.key);
                                } else {
                                  selectedFieldKeys.remove(field.key);
                                }
                              });
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Abbrechen'),
              ),
              FilledButton(
                onPressed: selectedFieldKeys.isEmpty
                    ? null
                    : () {
                        final selectedFields = fields
                            .where(
                              (field) => selectedFieldKeys.contains(field.key),
                            )
                            .toList(growable: false);
                        Navigator.of(dialogContext).pop(
                          _ArticleReportRequest(
                            variantFilter: selectedVariantFilter,
                            articleFilter: selectedArticleFilter,
                            archiveFilter: selectedArchiveFilter,
                            sortFieldKey: selectedSortFieldKey,
                            sortAscending: sortAscending,
                            selectedFields: selectedFields,
                            selectedFieldKeys: selectedFieldKeys.toSet(),
                            favorites: List<_ArticleReportFieldFavorite>.from(
                              favorites,
                            ),
                          ),
                        );
                      },
                child: const Text('PDF exportieren'),
              ),
            ],
          );
        },
      ),
    );

    if (request == null) {
      return;
    }

    if (mounted) {
      setState(() {
        _articleReportFieldSelection = request.selectedFieldKeys;
        _articleReportFieldFavorites = request.favorites;
      });
    }
    await _saveArticleReportFieldSelection(request.selectedFieldKeys);
    await _saveArticleReportFavorites(request.favorites);

    setState(() => _loading = true);
    try {
      final items = await _itemRepository.getCatalogueItems();
      final filteredItems = items
          .where(
            (row) =>
                _matchesArticleReportVariantFilter(
                  row,
                  request.variantFilter,
                ) &&
                _matchesArticleReportArticleFilter(
                  row,
                  request.articleFilter,
                ) &&
                _matchesArticleReportArchiveFilter(row, request.archiveFilter),
          )
          .toList(growable: false);

      final sortField = fieldsByKey[request.sortFieldKey];
      if (sortField != null) {
        filteredItems.sort((a, b) {
          final valueA = sortField.value(a).trim();
          final valueB = sortField.value(b).trim();

          final numericA = double.tryParse(valueA.replaceAll(',', '.'));
          final numericB = double.tryParse(valueB.replaceAll(',', '.'));

          final compare = numericA != null && numericB != null
              ? numericA.compareTo(numericB)
              : valueA.toLowerCase().compareTo(valueB.toLowerCase());
          return request.sortAscending ? compare : -compare;
        });
      } else {
        filteredItems.sort((a, b) => a.icId.compareTo(b.icId));
      }

      if (filteredItems.isEmpty) {
        _showFeedback('Keine Artikel fuer die gewaehlten Filter gefunden.');
        return;
      }

      final document = pw.Document();
      final fonts = await _loadPdfFonts();
      final headers = request.selectedFields
          .map((field) => _sanitizePdfText(field.label))
          .toList(growable: false);
      final columnWidths = <int, pw.TableColumnWidth>{
        for (var index = 0; index < request.selectedFields.length; index++)
          index: const pw.FlexColumnWidth(1),
      };
      final rows = filteredItems
          .map(
            (row) => request.selectedFields
                .map((field) => _sanitizePdfText(field.value(row).trim()))
                .toList(growable: false),
          )
          .toList(growable: false);

      document.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a3.landscape,
          theme: pw.ThemeData.withFont(base: fonts.base, bold: fonts.bold),
          build: (context) => [
            pw.Text(
              'Artikelkatalog Report',
              style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            pw.Text(
              _sanitizePdfText(
                'Varianten: ${request.variantFilter.label} | Artikel: ${request.articleFilter.label} | Status: ${request.archiveFilter.label} | Sortierung: ${sortField?.label ?? "Artikel-ID"} (${request.sortAscending ? "aufsteigend" : "absteigend"})',
              ),
              style: const pw.TextStyle(fontSize: 9),
            ),
            pw.SizedBox(height: 8),
            pw.TableHelper.fromTextArray(
              headers: headers,
              data: rows,
              columnWidths: columnWidths,
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey300,
              ),
              headerStyle: pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
              ),
              cellStyle: const pw.TextStyle(fontSize: 7),
              cellAlignment: pw.Alignment.centerLeft,
              cellPadding: const pw.EdgeInsets.all(3),
            ),
          ],
        ),
      );

      final fileName =
          'item_catalogue_report_${_buildFileTimestamp(DateTime.now())}.pdf';
      final targetDirectory = await _resolveInvoicePdfExportDirectory();
      final targetPath = p.join(targetDirectory, fileName);
      await File(targetPath).writeAsBytes(await document.save());
      _showFeedback('Artikelkatalog-Report exportiert nach: $targetPath');
    } catch (error) {
      _showFeedback('Artikelkatalog-Report Export fehlgeschlagen: $error');
      await _showLongErrorDialog(
        'Artikelkatalog-Report Export fehlgeschlagen',
        '$error',
      );
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _importCsv({bool replaceExisting = false}) async {
    setState(() => _loading = true);
    try {
      final initialDirectory = await _defaultPickerDirectory();
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['csv'],
        dialogTitle: 'CSV-Datei zum Importieren auswaehlen',
        initialDirectory: initialDirectory,
      );

      if (result.isEmpty) {
        return;
      }

      final file = result.single;
      final content = file.path != null
          ? await File(file.path!).readAsString()
          : utf8.decode(await file.readAsBytes());

      await _processImport(content, replaceExisting: replaceExisting);
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showFeedback('Dateiauswahl fehlgeschlagen: $error');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _importCsvWithReplacement() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Bestand vor Import loeschen?'),
        content: const Text(
          'Der bestehende Kundenbestand wird vor dem Import vollstaendig geloescht. Fortfahren?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Loeschen und importieren'),
          ),
        ],
      ),
    );

    if (confirmed != true) {
      return;
    }

    await _importCsv(replaceExisting: true);
  }

  Future<void> _processImport(
    String content, {
    bool replaceExisting = false,
  }) async {
    final customers = _customerCsvService.importCustomers(content);

    if (!mounted) {
      return;
    }

    if (customers.isEmpty) {
      _showFeedback('Keine gueltigen Kundendaten in der Datei gefunden.');
      return;
    }

    final validCustomers = <Customer>[];
    for (final customer in customers) {
      if (customer.cId.isEmpty ||
          customer.cLastName.isEmpty ||
          customer.cFirstName.isEmpty) {
        continue;
      }
      validCustomers.add(customer);
    }

    if (validCustomers.isEmpty) {
      _showFeedback('Keine gueltigen Kundendaten nach Validierung gefunden.');
      return;
    }

    await showCupertinoDialog<void>(
      context: context,
      builder: (dialogContext) => CsvImportPreviewDialog(
        customers: validCustomers,
        replaceExisting: replaceExisting,
        onConfirm: () async {
          await _performImport(
            validCustomers,
            replaceExisting: replaceExisting,
          );
        },
      ),
    );
  }

  Future<void> _performImport(
    List<Customer> customers, {
    bool replaceExisting = false,
  }) async {
    setState(() => _loading = true);
    try {
      var deleted = 0;
      if (replaceExisting) {
        deleted = await _repository.deleteAllCustomers();
      }

      final inserted = await _repository.bulkUpsert(customers);

      _showFeedback(
        replaceExisting
            ? '$inserted Kundendatensaetze importiert, $deleted alte Datensaetze geloescht.'
            : '$inserted Kundendatensaetze importiert.',
      );
    } catch (error) {
      _showFeedback('Import fehlgeschlagen: $error');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _exportCsv() async {
    setState(() => _loading = true);
    try {
      final customers = await _repository.getAll();
      final csv = _customerCsvService.exportCustomers(customers);

      final fileName =
          'customer_export_${DateTime.now().toIso8601String().replaceAll(':', '-')}.csv';
      final targetPath = await _resolveExportTargetPath(
        dialogTitle: 'CSV exportieren',
        fileName: fileName,
        allowedExtensions: const ['csv'],
      );

      await File(targetPath).writeAsString(csv);
      _showFeedback('CSV exportiert nach: $targetPath');
    } catch (error) {
      _showFeedback('Export fehlgeschlagen: $error');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  String _csvEscape(String value) {
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  String _countryNameFromDeliveryCode(
    String? countryCode,
    Map<String, String> countryNameByCode,
  ) {
    final normalized = countryCode?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty || normalized == '-') {
      return '';
    }
    return countryNameByCode[normalized] ?? normalized.toUpperCase();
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

  String _sanitizePdfText(String text) {
    return text
        .replaceAll('•', '-')
        .replaceAll('→', '->')
        .replaceAll('←', '<-')
        .replaceAll('↔', '<->')
        .replaceAll('°', 'deg')
        .replaceAll('×', 'x')
        .replaceAll('÷', '/')
        .replaceAll('√', 'sqrt')
        .replaceAll('±', '+/-')
        .replaceAll('™', '(TM)')
        .replaceAll('®', '(R)')
        .replaceAll('©', '(C)');
  }

  Future<_PdfFonts> _loadPdfFonts() async {
    try {
      try {
        final notoData = await rootBundle.load(
          'lib/fonts/NotoSans-Regular.ttf',
        );
        final notoBoldData = await rootBundle.load(
          'lib/fonts/NotoSans-Bold.ttf',
        );
        return _PdfFonts(
          base: pw.Font.ttf(notoData),
          bold: pw.Font.ttf(notoBoldData),
        );
      } catch (_) {
        // Fallback to Roboto when Noto is not available.
      }

      final baseData = await rootBundle.load('lib/fonts/Roboto-Regular.ttf');
      final boldData = await rootBundle.load('lib/fonts/Roboto-Bold.ttf');
      return _PdfFonts(
        base: pw.Font.ttf(baseData),
        bold: pw.Font.ttf(boldData),
      );
    } catch (_) {
      return _PdfFonts(
        base: pw.Font.helvetica(),
        bold: pw.Font.helveticaBold(),
      );
    }
  }

  Future<void> _showLongErrorDialog(String title, String message) async {
    if (!mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(child: SelectableText(message)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Schliessen'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportLocationsCsv() async {
    setState(() => _loading = true);
    try {
      final customers = await _repository.getAll();
      final countries = await _repository.getAllCountries();
      final countryNameByCode = <String, String>{
        for (final country in countries)
          country.coTld.toLowerCase(): country.coName,
      };

      final buffer = StringBuffer('street,zip,city,country,lat,lon\n');
      final lastRowByAddress = <String, String>{};
      for (final customer in customers) {
        final street =
            '${customer.cStreetD.trim()} ${customer.cHouseNumberD.trim()}'
                .trim();
        final zip = customer.cPostalCodeD.trim();
        final city = customer.cCityD.trim();
        final country = _countryNameFromDeliveryCode(
          customer.cCountryDId,
          countryNameByCode,
        );
        final lat = customer.cLat.toString();
        final lon = customer.cLon.toString();
        final addressKey =
            '${street.toLowerCase()}|${zip.toLowerCase()}|${city.toLowerCase()}';

        lastRowByAddress[addressKey] =
            '${_csvEscape(street)},${_csvEscape(zip)},${_csvEscape(city)},${_csvEscape(country)},${_csvEscape(lat)},${_csvEscape(lon)}';
      }

      for (final row in lastRowByAddress.values) {
        buffer.writeln(row);
      }

      final fileName =
          'af_locations_${_buildFileTimestamp(DateTime.now())}.csv';

      final targetPath = await _resolveExportTargetPath(
        dialogTitle: 'Customers locations als CSV exportieren',
        fileName: fileName,
        allowedExtensions: const ['csv'],
      );
      await File(targetPath).writeAsString(buffer.toString());
      _showFeedback('Locations-CSV exportiert nach: $targetPath');
    } catch (error) {
      _showFeedback('Locations-Export fehlgeschlagen: $error');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _exportCountryCsv() async {
    setState(() => _loading = true);
    try {
      final countries = await _repository.getAllCountries();
      final exportedCodes = <String>{};
      final buffer = StringBuffer('co_tld,co_name\n');
      for (final country in countries) {
        final tld = country.coTld.trim().toLowerCase();
        if (!_validCountryCodePattern.hasMatch(tld)) {
          continue;
        }
        if (!exportedCodes.add(tld)) {
          continue;
        }
        final name = country.coName.trim();
        buffer.writeln('${_csvEscape(tld)},${_csvEscape(name)}');
      }

      final fileName =
          'country_tld_export_${DateTime.now().toIso8601String().replaceAll(':', '-')}.csv';
      final targetPath = await _resolveExportTargetPath(
        dialogTitle: 'Laender als CSV exportieren',
        fileName: fileName,
        allowedExtensions: const ['csv'],
      );
      await File(targetPath).writeAsString(buffer.toString());
      _showFeedback('Laender-CSV exportiert nach: $targetPath');
    } catch (error) {
      _showFeedback('Laender-Export fehlgeschlagen: $error');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _cleanupInvalidCountriesWithPreview() async {
    setState(() => _loading = true);
    try {
      final countries = await _repository.getAllCountries();
      final customers = await _repository.getAll();

      final referencedCodes = <String>{
        for (final c in customers)
          ...[
            c.cCountryBId?.trim().toLowerCase() ?? '',
            c.cCountryDId?.trim().toLowerCase() ?? '',
          ].where((code) => code.isNotEmpty),
      };

      final invalidCountries =
          countries.where((country) {
            final code = country.coTld.trim().toLowerCase();
            return !_validCountryCodePattern.hasMatch(code);
          }).toList()..sort(
            (a, b) => a.coTld.toLowerCase().compareTo(b.coTld.toLowerCase()),
          );

      if (!mounted) {
        return;
      }

      if (invalidCountries.isEmpty) {
        _showFeedback('Keine ungueltigen Laender-Codes gefunden.');
        return;
      }

      final deletable = <CountryTld>[];
      final blocked = <CountryTld>[];

      for (final country in invalidCountries) {
        final code = country.coTld.trim().toLowerCase();
        if (referencedCodes.contains(code)) {
          blocked.add(country);
        } else {
          deletable.add(country);
        }
      }

      String formatCountries(List<CountryTld> entries) {
        if (entries.isEmpty) {
          return '-';
        }
        return entries
            .map(
              (entry) =>
                  '${entry.coTld.trim().toLowerCase()} (${entry.coName.trim()})',
            )
            .join('\n');
      }

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Ungueltige Laender-Codes bereinigen'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Gefunden: ${invalidCountries.length} ungueltige Eintraege',
                ),
                const SizedBox(height: 10),
                Text('Werden geloescht (${deletable.length}):'),
                const SizedBox(height: 4),
                Text(
                  formatCountries(deletable),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
                const SizedBox(height: 10),
                Text(
                  'Nicht loeschbar wegen Kundenreferenzen (${blocked.length}):',
                ),
                const SizedBox(height: 4),
                Text(
                  formatCountries(blocked),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: deletable.isEmpty
                  ? null
                  : () => Navigator.of(dialogContext).pop(true),
              child: const Text('Loeschen'),
            ),
          ],
        ),
      );

      if (confirmed != true) {
        return;
      }

      final deleted = await _repository.deleteCountriesByCodes(
        deletable.map((entry) => entry.coTld).toList(),
      );

      _showFeedback(
        '$deleted ungueltige Laender geloescht. ${blocked.length} waren referenziert und wurden uebersprungen.',
      );
    } catch (error) {
      _showFeedback('Bereinigung fehlgeschlagen: $error');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _importCountryCsv() async {
    setState(() => _loading = true);
    try {
      final initialDirectory = await _defaultPickerDirectory();
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['csv'],
        dialogTitle: 'country_tld.csv auswaehlen',
        initialDirectory: initialDirectory,
      );

      if (result.isEmpty) {
        return;
      }

      final file = result.single;
      final path = file.path;
      if (path == null || path.isEmpty) {
        throw Exception('Dateipfad konnte nicht gelesen werden.');
      }

      final content = await File(path).readAsString();
      final countries = _countryCsvService.importCountries(content);

      if (countries.isEmpty) {
        _showFeedback('Keine gueltigen Laender in country_tld.csv gefunden.');
        return;
      }

      final inserted = await _repository.bulkUpsertCountries(countries);
      _showFeedback('$inserted Laender importiert.');
    } catch (error) {
      _showFeedback('country_tld Import fehlgeschlagen: $error');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Import / Export',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            'Datenaktionen fuer Kunden, Laender und Artikelkatalog.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (_loading) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Kunden',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _loading ? null : _importCsv,
                        icon: const Icon(Icons.upload),
                        label: const Text('Kunden aus CSV importieren'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _loading ? null : _importCsvWithReplacement,
                        icon: const Icon(Icons.delete_forever_outlined),
                        label: const Text(
                          'Kunden importieren (Bestand loeschen)',
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: _loading ? null : _exportCsv,
                        icon: const Icon(Icons.download),
                        label: const Text('Kunden exportieren'),
                      ),
                      FilledButton.icon(
                        onPressed: _loading ? null : _exportLocationsCsv,
                        icon: const Icon(Icons.map_outlined),
                        label: const Text('Kunden-Standorte exportieren'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Artikelkatalog',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: _loading
                            ? null
                            : _exportArticleCatalogueReportPdf,
                        icon: const Icon(Icons.picture_as_pdf_outlined),
                        label: const Text('Artikelkatalog-Report als PDF'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Laender',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _loading ? null : _importCountryCsv,
                        icon: const Icon(Icons.upload),
                        label: const Text('Laender importieren'),
                      ),
                      FilledButton.icon(
                        onPressed: _loading ? null : _exportCountryCsv,
                        icon: const Icon(Icons.download),
                        label: const Text('Laender exportieren'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _loading
                            ? null
                            : _cleanupInvalidCountriesWithPreview,
                        icon: const Icon(Icons.cleaning_services_outlined),
                        label: const Text('Ungueltige Laender bereinigen'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _ArticleReportVariantFilter {
  all('Alle Varianten'),
  withVariants('Varianten'),
  withoutVariants('Ohne Varianten');

  const _ArticleReportVariantFilter(this.label);
  final String label;
}

enum _ArticleReportArticleFilter {
  all('Alle Artikel'),
  zbOnly('ZB-Komponenten'),
  withoutZb('Ohne ZB-Komponenten');

  const _ArticleReportArticleFilter(this.label);
  final String label;
}

enum _ArticleReportArchiveFilter {
  activeOnly('Aktive Artikel'),
  archivedOnly('Archivierte Artikel'),
  all('Alle');

  const _ArticleReportArchiveFilter(this.label);
  final String label;
}

class _ArticleReportField {
  const _ArticleReportField({
    required this.key,
    required this.label,
    required this.value,
  });

  final String key;
  final String label;
  final String Function(ItemCatalogueRow row) value;
}

class _ArticleReportFieldFavorite {
  const _ArticleReportFieldFavorite({
    required this.name,
    required this.fieldKeys,
  });

  factory _ArticleReportFieldFavorite.fromMap(Map<String, dynamic> map) {
    final rawKeys = map['fieldKeys'];
    final keys = rawKeys is List
        ? rawKeys.map((key) => key.toString()).toList(growable: false)
        : const <String>[];
    return _ArticleReportFieldFavorite(
      name: map['name']?.toString().trim() ?? '',
      fieldKeys: keys,
    );
  }

  final String name;
  final List<String> fieldKeys;

  _ArticleReportFieldFavorite copyWith({
    String? name,
    List<String>? fieldKeys,
  }) {
    return _ArticleReportFieldFavorite(
      name: name ?? this.name,
      fieldKeys: fieldKeys ?? this.fieldKeys,
    );
  }

  Map<String, Object?> toMap() {
    return {'name': name, 'fieldKeys': fieldKeys};
  }
}

class _ArticleReportRequest {
  const _ArticleReportRequest({
    required this.variantFilter,
    required this.articleFilter,
    required this.archiveFilter,
    required this.sortFieldKey,
    required this.sortAscending,
    required this.selectedFields,
    required this.selectedFieldKeys,
    required this.favorites,
  });

  final _ArticleReportVariantFilter variantFilter;
  final _ArticleReportArticleFilter articleFilter;
  final _ArticleReportArchiveFilter archiveFilter;
  final String sortFieldKey;
  final bool sortAscending;
  final List<_ArticleReportField> selectedFields;
  final Set<String> selectedFieldKeys;
  final List<_ArticleReportFieldFavorite> favorites;
}

class _PdfFonts {
  const _PdfFonts({required this.base, required this.bold});

  final pw.Font base;
  final pw.Font bold;
}
