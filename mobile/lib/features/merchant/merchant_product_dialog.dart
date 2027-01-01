import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/catalog/catalog_image_suggestions.dart';
import '../../core/theme/bfc_colors.dart';
import '../../core/utils/formatters.dart';
import '../../domain/catalog/category_variant_config.dart';
import '../../domain/catalog/product_option_config.dart';
import '../../domain/models/bfc_models.dart';
import '../customer/product_option_panel.dart';

class MerchantProductDraft {
  const MerchantProductDraft({
    required this.title,
    required this.description,
    required this.pricePkr,
    required this.categoryId,
    required this.variants,
    required this.optionConfig,
    this.imageUrl,
    this.imageBytes,
  });

  final String title;
  final String description;
  final int pricePkr;
  final String categoryId;
  final List<MerchantProductVariantDraft> variants;
  final ProductOptionConfig optionConfig;
  final String? imageUrl;
  final List<int>? imageBytes;
}

const _categories = [
  'PIZZA',
  'BURGERS',
  'ROLLS',
  'SHAWARMA',
  'CHICKEN',
  'FRIES',
  'DRINKS',
];

Future<MerchantProductDraft?> showMerchantProductDialog(
  BuildContext context, {
  MerchantCatalogProduct? product,
}) {
  return showDialog<MerchantProductDraft>(
    context: context,
    builder: (context) => _MerchantProductDialog(product: product),
  );
}

class _VariantRow {
  _VariantRow({
    this.id,
    required String name,
    String subtitle = '',
    String price = '',
  }) : name = TextEditingController(text: name),
       subtitle = TextEditingController(text: subtitle),
       price = TextEditingController(text: price);

  final String? id;
  final TextEditingController name;
  final TextEditingController subtitle;
  final TextEditingController price;

  void dispose() {
    name.dispose();
    subtitle.dispose();
    price.dispose();
  }
}

class _ChoiceDraft {
  _ChoiceDraft({
    required this.id,
    required this.label,
    required this.selected,
    required this.included,
    String price = '',
  }) : price = TextEditingController(text: price);

  final String id;
  final String label;
  bool selected;
  bool included;
  final TextEditingController price;

  void dispose() => price.dispose();
}

class _GroupDraft {
  _GroupDraft({
    required this.id,
    required this.title,
    required this.required,
    required this.multi,
    required this.merchantHint,
    required this.choices,
  });

  final String id;
  final String title;
  final bool required;
  final bool multi;
  final String merchantHint;
  final List<_ChoiceDraft> choices;

  void dispose() {
    for (final choice in choices) {
      choice.dispose();
    }
  }
}

class _MerchantProductDialog extends StatefulWidget {
  const _MerchantProductDialog({this.product});

  final MerchantCatalogProduct? product;

  @override
  State<_MerchantProductDialog> createState() => _MerchantProductDialogState();
}

class _MerchantProductDialogState extends State<_MerchantProductDialog> {
  late final TextEditingController _title;
  late final TextEditingController _description;
  late final TextEditingController _price;
  late String _category;
  late CategoryVariantProfile _profile;
  final List<_VariantRow> _variants = [];
  final List<_GroupDraft> _groups = [];
  String? _imageUrl;
  List<int>? _imageBytes;
  String? _error;
  String? _previewVariantId;
  SelectedProductOptions _previewOptions = const SelectedProductOptions();

  @override
  void initState() {
    super.initState();
    final product = widget.product;
    _title = TextEditingController(text: product?.title ?? '');
    _description = TextEditingController(text: product?.description ?? '');
    _price = TextEditingController(
      text: product == null ? '' : '${product.pricePkr}',
    );
    final category = (product?.categoryId ?? 'PIZZA').toUpperCase();
    _category = _categories.contains(category) ? category : 'PIZZA';
    _profile = resolveCategoryVariantProfile(
      categoryId: _category,
      title: _title.text,
    );
    if (product != null && product.variants.isNotEmpty) {
      for (final variant in product.variants) {
        _variants.add(
          _VariantRow(
            id: variant.id,
            name: variant.name,
            subtitle: variant.sizeMeasurement ?? '',
            price: variant.pricePkr > 0 ? '${variant.pricePkr}' : '',
          ),
        );
      }
      _loadGroups(product.optionConfig);
    } else {
      _applyProfileDefaults();
    }
    _imageUrl = product?.imageUrl;
    _title.addListener(_onTitleChanged);
  }

  @override
  void dispose() {
    _title.removeListener(_onTitleChanged);
    _title.dispose();
    _description.dispose();
    _price.dispose();
    _clearVariants();
    _clearGroups();
    super.dispose();
  }

  void _clearVariants() {
    for (final variant in _variants) {
      variant.dispose();
    }
    _variants.clear();
  }

  void _clearGroups() {
    for (final group in _groups) {
      group.dispose();
    }
    _groups.clear();
  }

  void _onTitleChanged() {
    final next = resolveCategoryVariantProfile(
      categoryId: _category,
      title: _title.text,
    );
    if (next.id != _profile.id && widget.product == null) {
      setState(() {
        _profile = next;
        _applyProfileDefaults();
        _error = null;
      });
      return;
    }
    setState(() {});
  }

  void _applyProfileDefaults() {
    _clearVariants();
    _clearGroups();
    for (final preset in _profile.defaultRows) {
      _variants.add(_VariantRow(name: preset.name, subtitle: preset.subtitle));
    }
    _loadGroups(const ProductOptionConfig());
    _previewVariantId = null;
  }

  void _loadGroups(ProductOptionConfig saved) {
    _clearGroups();
    for (final template in _profile.groups) {
      ProductOptionGroup? existing;
      for (final group in saved.groups) {
        if (group.id == template.id) existing = group;
      }
      _groups.add(
        _GroupDraft(
          id: template.id,
          title: template.title,
          required: template.required,
          multi: template.multi,
          merchantHint: template.merchantHint,
          choices: [
            for (final choice in template.choices)
              _choiceFrom(choice, existing),
          ],
        ),
      );
    }
  }

  _ChoiceDraft _choiceFrom(
    OptionChoiceTemplate template,
    ProductOptionGroup? existing,
  ) {
    ProductOptionChoice? saved;
    if (existing != null) {
      for (final choice in existing.choices) {
        if (choice.id == template.id) saved = choice;
      }
    }
    final selected = existing == null
        ? template.id != 'extra_cheese' &&
              template.id != 'extra_patty' &&
              template.id != 'stuffed'
        : saved != null;
    final price = saved?.pricePkr ?? template.pricePkr;
    return _ChoiceDraft(
      id: template.id,
      label: template.label,
      selected: selected,
      included: price <= 0,
      price: price > 0 ? '$price' : '',
    );
  }

  bool _hasVariant(String name) {
    final normalized = name.trim().toLowerCase();
    return _variants.any(
      (item) => item.name.text.trim().toLowerCase() == normalized,
    );
  }

  void _addPreset(VariantPreset preset) {
    final name = formatVariantUnit(preset.name, _profile);
    if (_hasVariant(name)) return;
    setState(() {
      _variants.add(_VariantRow(name: name, subtitle: preset.subtitle));
      _error = null;
    });
  }

  void _addBlankRow() {
    setState(() {
      _variants.add(_VariantRow(name: '', subtitle: ''));
      _error = null;
    });
  }

  void _removeVariant(int index) {
    setState(() {
      _variants.removeAt(index).dispose();
      _error = null;
    });
  }

  Future<void> _pickPhoto() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    setState(() {
      _imageBytes = bytes;
      _imageUrl = null;
    });
  }

  ProductOptionConfig _optionConfig() {
    return ProductOptionConfig(
      profileId: _profile.wire,
      sectionTitle: _profile.sectionTitle,
      groups: [
        for (final group in _groups)
          ProductOptionGroup(
            id: group.id,
            title: group.title,
            required: group.required,
            multi: group.multi,
            choices: [
              for (final choice in group.choices)
                if (choice.selected)
                  ProductOptionChoice(
                    id: choice.id,
                    label: choice.label,
                    pricePkr: choice.included
                        ? 0
                        : int.tryParse(choice.price.text.trim()) ?? 0,
                  ),
            ],
          ),
      ],
    );
  }

  void _submit() {
    final title = _title.text.trim();
    final variants = <MerchantProductVariantDraft>[];
    for (final row in _variants) {
      final name = formatVariantUnit(row.name.text, _profile);
      final price = int.tryParse(row.price.text.trim()) ?? 0;
      if (name.isEmpty) {
        setState(() => _error = 'Enter a ${_profile.unitLabel} for each row.');
        return;
      }
      if (price <= 0) {
        setState(() => _error = 'Enter a price above zero for $name.');
        return;
      }
      variants.add(
        MerchantProductVariantDraft(
          id: row.id,
          name: name,
          pricePkr: price,
          sizeMeasurement: row.subtitle.text.trim(),
        ),
      );
    }
    final options = _optionConfig();
    for (final group in options.groups) {
      if (group.required && group.choices.isEmpty) {
        setState(
          () => _error = 'Select at least one ${group.title.toLowerCase()}.',
        );
        return;
      }
    }
    final price = variants.isEmpty
        ? int.tryParse(_price.text.trim()) ?? 0
        : variants.map((item) => item.pricePkr).reduce((a, b) => a < b ? a : b);
    if (title.length < 2 || price <= 0) {
      setState(
        () => _error = variants.isEmpty
            ? 'Enter a product title and a price above zero.'
            : 'Enter a product title.',
      );
      return;
    }
    Navigator.pop(
      context,
      MerchantProductDraft(
        title: title,
        description: _description.text.trim(),
        pricePkr: price,
        categoryId: _category,
        variants: variants,
        optionConfig: options,
        imageUrl: _imageUrl,
        imageBytes: _imageBytes,
      ),
    );
  }

  String? get _platterWarning {
    if (_profile.id != VariantProfileId.pieces) return null;
    final smallest = smallestPieceCount(_variants.map((row) => row.name.text));
    if (smallest == null || smallest > 6) return null;
    if (!looksLikeLargePlatterImage(_imageUrl)) return null;
    return 'This photo looks like a large platter. Use a photo that matches the $smallest Pcs portion, or add a separate larger portion.';
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = suggestCatalogImages(
      title: _title.text,
      category: _category,
    );
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 860 && size.height >= 420;
    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: size.height < 500 ? 12 : 24,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: wide ? 980 : math.min(520, size.width - 24),
          maxHeight: size.height * (size.height < 500 ? 0.94 : 0.9),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.product == null ? 'Add product' : 'Edit product',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Expanded(
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: _form(suggestions)),
                          const SizedBox(width: 16),
                          SizedBox(
                            width: math.min(320, size.width * 0.34),
                            child: _preview(),
                          ),
                        ],
                      )
                    : ListView(
                        children: [
                          _formFields(suggestions),
                          const SizedBox(height: 16),
                          _preview(),
                        ],
                      ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: BfcColors.red)),
              ],
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: _submit,
                    child: const Text('Submit for approval'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _form(List<CatalogImageSuggestion> suggestions) {
    return SingleChildScrollView(child: _formFields(suggestions));
  }

  Widget _formFields(List<CatalogImageSuggestion> suggestions) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _title,
          decoration: const InputDecoration(labelText: 'Title'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _description,
          decoration: const InputDecoration(labelText: 'Short description'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: ValueKey(_category),
          initialValue: _category,
          decoration: const InputDecoration(
            labelText: 'Category',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final category in _categories)
              DropdownMenuItem(value: category, child: Text(category)),
          ],
          onChanged: (value) {
            if (value == null) return;
            setState(() {
              _category = value;
              _profile = resolveCategoryVariantProfile(
                categoryId: _category,
                title: _title.text,
              );
              _applyProfileDefaults();
              _error = null;
            });
          },
        ),
        const SizedBox(height: 8),
        Text(
          '${_profile.sectionTitle} · ${_profile.unitLabel}',
          style: const TextStyle(
            color: BfcColors.mutedText,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (_variants.isEmpty) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _price,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Price (PKR)',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
        const SizedBox(height: 18),
        Text(
          _profile.builderTitle,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 2),
        Text(
          _profile.builderHint,
          style: const TextStyle(color: BfcColors.mutedText, fontSize: 12),
        ),
        const SizedBox(height: 10),
        for (var index = 0; index < _variants.length; index++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _variants[index].name,
                        decoration: InputDecoration(
                          labelText: _profile.unitLabel,
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _variants[index].price,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Price',
                          prefixText: 'Rs. ',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove row',
                      onPressed: () => _removeVariant(index),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _variants[index].subtitle,
                  decoration: const InputDecoration(
                    labelText: 'Label (optional)',
                    hintText: 'Regular, Serves 1, Serves 3-4',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in [
              ..._profile.defaultRows,
              ..._profile.quickAdd,
            ])
              if (!_hasVariant(preset.name))
                OutlinedButton(
                  onPressed: () => _addPreset(preset),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: BfcColors.charcoal,
                    side: const BorderSide(color: BfcColors.border),
                    shape: const StadiumBorder(),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text('+ ${preset.name}'),
                ),
          ],
        ),
        const SizedBox(height: 10),
        CustomPaint(
          painter: const _DashedRoundedBorder(
            color: BfcColors.redBorder,
            radius: 12,
          ),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _addBlankRow,
              icon: const Icon(Icons.add, color: BfcColors.red),
              label: Text('Add ${_profile.unitLabel} row'),
              style: OutlinedButton.styleFrom(
                foregroundColor: BfcColors.red,
                side: BorderSide.none,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 14,
                ),
              ),
            ),
          ),
        ),
        for (final group in _groups) ...[
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  group.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              if (group.id == 'flavor')
                TextButton(
                  onPressed: () => setState(() {
                    final allSelected = group.choices.every(
                      (choice) => choice.selected,
                    );
                    for (final choice in group.choices) {
                      choice.selected = !allSelected;
                    }
                  }),
                  child: Text(
                    group.choices.every((choice) => choice.selected)
                        ? 'Clear all'
                        : 'Select all',
                  ),
                ),
            ],
          ),
          Text(
            group.merchantHint,
            style: const TextStyle(color: BfcColors.mutedText, fontSize: 12),
          ),
          const SizedBox(height: 6),
          for (final choice in group.choices)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Checkbox(
                    value: choice.selected,
                    onChanged: (value) =>
                        setState(() => choice.selected = value ?? false),
                  ),
                  Expanded(child: Text(choice.label)),
                  if (choice.selected &&
                      (group.id == 'dip' ||
                          group.id == 'crust' ||
                          group.id == 'addon')) ...[
                    const Text('Included', style: TextStyle(fontSize: 12)),
                    Switch(
                      value: choice.included,
                      onChanged: (value) =>
                          setState(() => choice.included = value),
                    ),
                    if (!choice.included)
                      SizedBox(
                        width: 88,
                        child: TextField(
                          controller: choice.price,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Extra',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                  ],
                ],
              ),
            ),
        ],
        const SizedBox(height: 16),
        const Text('Photo', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text(
          'Upload your own photo, or use a suggested image from the BFC image library.',
          style: TextStyle(color: BfcColors.mutedText, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _pickPhoto,
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(
                _imageBytes == null ? 'Upload photo' : 'Photo selected',
              ),
            ),
            if (_imageUrl != null && _imageUrl!.startsWith('assets/'))
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset(
                  _imageUrl!,
                  width: 52,
                  height: 52,
                  fit: BoxFit.cover,
                ),
              ),
          ],
        ),
        if (_platterWarning != null) ...[
          const SizedBox(height: 8),
          Text(
            _platterWarning!,
            style: const TextStyle(color: BfcColors.orange),
          ),
        ],
        const SizedBox(height: 10),
        const Text(
          'Suggested images',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final suggestion in suggestions)
              InkWell(
                onTap: () => setState(() {
                  _imageUrl = suggestion.assetPath;
                  _imageBytes = null;
                }),
                child: Container(
                  width: 72,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _imageUrl == suggestion.assetPath
                          ? BfcColors.red
                          : BfcColors.border,
                      width: _imageUrl == suggestion.assetPath ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.asset(
                          suggestion.assetPath,
                          width: 64,
                          height: 48,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        suggestion.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _preview() {
    final options = _optionConfig();
    final variants = <ProductVariantOption>[
      for (var i = 0; i < _variants.length; i++)
        ProductVariantOption(
          id: 'preview_$i',
          label: formatVariantUnit(_variants[i].name.text, _profile).isEmpty
              ? 'Portion'
              : formatVariantUnit(_variants[i].name.text, _profile),
          customerPricePkr: int.tryParse(_variants[i].price.text.trim()) ?? 0,
          sizeMeasurement: _variants[i].subtitle.text.trim().isEmpty
              ? null
              : _variants[i].subtitle.text.trim(),
          sortOrder: i,
        ),
    ];
    _previewVariantId ??= variants.isEmpty ? null : variants.first.id;
    if (variants.isNotEmpty &&
        variants.every((item) => item.id != _previewVariantId)) {
      _previewVariantId = variants.first.id;
    }
    ProductVariantOption? selected;
    for (final variant in variants) {
      if (variant.id == _previewVariantId) selected = variant;
    }
    final unit =
        selected?.customerPricePkr ?? int.tryParse(_price.text.trim()) ?? 0;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: BfcColors.background,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: BfcColors.border),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Customer preview',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            const Text(
              'Prices here are the merchant prices entered above.',
              style: TextStyle(color: BfcColors.mutedText, fontSize: 12),
            ),
            const SizedBox(height: 10),
            Text(
              _title.text.trim().isEmpty ? 'Product title' : _title.text.trim(),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            const SizedBox(height: 4),
            Text(
              _description.text.trim().isEmpty
                  ? 'Short description'
                  : _description.text.trim(),
              style: const TextStyle(color: BfcColors.mutedText),
            ),
            const SizedBox(height: 12),
            ProductOptionPanel(
              sectionTitle: _profile.sectionTitle,
              variants: variants,
              selectedVariantId: _previewVariantId,
              onSelectVariant: (id) => setState(() => _previewVariantId = id),
              config: options,
              selection: _previewOptions,
              onToggleChoice: (group, choiceId) => setState(
                () => _previewOptions = _previewOptions.toggle(group, choiceId),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'From ${formatPkr(unit + _previewOptions.extraPricePkr(options))}',
              style: const TextStyle(
                color: BfcColors.red,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedRoundedBorder extends CustomPainter {
  const _DashedRoundedBorder({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(radius),
        ).deflate(0.7),
      );
    const dash = 6.0;
    const gap = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + dash, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRoundedBorder oldDelegate) {
    return oldDelegate.color != color || oldDelegate.radius != radius;
  }
}
