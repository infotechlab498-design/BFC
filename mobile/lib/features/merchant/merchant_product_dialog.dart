import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/catalog/catalog_image_suggestions.dart';
import '../../core/theme/bfc_colors.dart';
import '../../domain/models/bfc_models.dart';

class MerchantProductDraft {
  const MerchantProductDraft({
    required this.title,
    required this.description,
    required this.pricePkr,
    required this.categoryId,
    required this.variants,
    this.imageUrl,
    this.imageBytes,
  });

  final String title;
  final String description;
  final int pricePkr;
  final String categoryId;
  final List<MerchantProductVariantDraft> variants;
  final String? imageUrl;
  final List<int>? imageBytes;
}

const _sizePresets = ['Small', 'Medium', 'Large', 'XL'];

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
  _VariantRow({this.id, required this.name, String price = ''})
    : price = TextEditingController(text: price);

  final String? id;
  final String name;
  final TextEditingController price;

  void dispose() => price.dispose();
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
  final List<_VariantRow> _variants = [];
  String? _imageUrl;
  List<int>? _imageBytes;
  String? _error;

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
    for (final variant
        in product?.variants ?? const <MerchantProductVariantDraft>[]) {
      _variants.add(
        _VariantRow(
          id: variant.id,
          name: variant.name,
          price: variant.pricePkr > 0 ? '${variant.pricePkr}' : '',
        ),
      );
    }
    _imageUrl = product?.imageUrl;
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _price.dispose();
    for (final variant in _variants) {
      variant.dispose();
    }
    super.dispose();
  }

  bool _hasVariant(String name) {
    final normalized = name.trim().toLowerCase();
    return _variants.any(
      (item) => item.name.trim().toLowerCase() == normalized,
    );
  }

  void _addVariant(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || _hasVariant(trimmed)) return;
    setState(() {
      _variants.add(_VariantRow(name: trimmed));
      _error = null;
    });
  }

  Future<void> _addCustomVariant() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Custom variant'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Variant name',
            hintText: 'Extra Cheese, Stuffed Crust',
          ),
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty) return;
    if (_hasVariant(name)) {
      setState(() => _error = 'That variant is already on this product.');
      return;
    }
    _addVariant(name);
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

  void _submit() {
    final title = _title.text.trim();
    final variants = <MerchantProductVariantDraft>[];
    for (final row in _variants) {
      final price = int.tryParse(row.price.text.trim()) ?? 0;
      if (price <= 0) {
        setState(() => _error = 'Enter a price above zero for ${row.name}.');
        return;
      }
      variants.add(
        MerchantProductVariantDraft(
          id: row.id,
          name: row.name,
          pricePkr: price,
        ),
      );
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
        imageUrl: _imageUrl,
        imageBytes: _imageBytes,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = suggestCatalogImages(
      title: _title.text,
      category: _category,
    );
    return AlertDialog(
      title: Text(widget.product == null ? 'Add product' : 'Edit product'),
      content: SizedBox(
        width: 460,
        height: MediaQuery.sizeOf(context).height * 0.68,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _title,
                decoration: const InputDecoration(labelText: 'Title'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _description,
                decoration: const InputDecoration(
                  labelText: 'Short description',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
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
                  setState(() => _category = value);
                },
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
                ),
              ],
              const SizedBox(height: 18),
              const Text(
                'Variants & Sizes',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 2),
              const Text(
                'Add a size or custom option, then set its price.',
                style: TextStyle(color: BfcColors.mutedText, fontSize: 12),
              ),
              const SizedBox(height: 10),
              for (var index = 0; index < _variants.length; index++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _variants[index].name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      SizedBox(
                        width: 132,
                        child: TextField(
                          controller: _variants[index].price,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: InputDecoration(
                            prefixIcon: const Padding(
                              padding: EdgeInsets.only(left: 10, right: 4),
                              child: Text('PKR'),
                            ),
                            prefixIconConstraints: const BoxConstraints(
                              minWidth: 0,
                              minHeight: 0,
                            ),
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove ${_variants[index].name}',
                        onPressed: () => _removeVariant(index),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in _sizePresets)
                    if (!_hasVariant(preset))
                      OutlinedButton(
                        onPressed: () => _addVariant(preset),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: BfcColors.charcoal,
                          side: const BorderSide(color: BfcColors.border),
                          shape: const StadiumBorder(),
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text('+ $preset'),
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
                    onPressed: _addCustomVariant,
                    icon: const Icon(Icons.add, color: BfcColors.red),
                    label: const Text(
                      'Add custom variant (e.g., Extra Cheese, Stuffed Crust)',
                    ),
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
              const SizedBox(height: 16),
              const Text(
                'Photo',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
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
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: BfcColors.red)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Submit for approval'),
        ),
      ],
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
