import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/media/cloudinary_upload_service.dart';
import '../../core/theme/bfc_colors.dart';
import '../../core/widgets/food_image.dart';
import '../../data/repositories/deal_repository.dart';
import '../../domain/models/deal_models.dart';
import '../../state/app_controller.dart';
import 'deal_form_layout.dart';
import 'menu_product_picker_sheet.dart';

const _dealRed = Color(0xFFE11D48);
const _dealBorder = Color(0xFFE2E8F0);
const _dealMuted = Color(0xFFF8FAFC);

class CreateDealScreen extends ConsumerStatefulWidget {
  const CreateDealScreen({super.key});

  @override
  ConsumerState<CreateDealScreen> createState() => _CreateDealScreenState();
}

class _CreateDealScreenState extends ConsumerState<CreateDealScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _dealPrice = TextEditingController();
  final _uploads = CloudinaryUploadService();
  late final DealRepository _deals;

  final List<DealItemModel> _items = [];
  final Set<String> _selectedAreaIds = {};
  List<DealMenuProduct> _menu = const [];
  List<DealAreaChoice> _areas = const [];
  Uint8List? _bannerBytes;
  bool _loading = true;
  bool _publishing = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _deals = DealRepository(catalog: ref.read(bfcRepositoryProvider));
    _dealPrice.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _dealPrice.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final menu = await _deals.listMenuProducts();
      final areas = await _deals.listDeliveryAreas();
      if (!mounted) return;
      setState(() {
        _menu = menu;
        _areas = areas;
        _selectedAreaIds
          ..clear()
          ..addAll(areas.where((area) => area.covered).map((area) => area.id));
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = _deals.friendlyError(error);
      });
    }
  }

  int get _originalValue => dealOriginalValuePkr(_items);

  int get _parsedDealPrice =>
      int.tryParse(_dealPrice.text.replaceAll(',', '').trim()) ?? 0;

  bool get _priceOk =>
      _originalValue > 0 &&
      _parsedDealPrice > 0 &&
      _parsedDealPrice < _originalValue;

  Future<void> _pickBanner() async {
    try {
      final picked = await _uploads.pickDealBanner();
      if (picked == null || !mounted) return;
      setState(() => _bannerBytes = picked.bytes);
    } catch (error) {
      _show(_deals.friendlyError(error));
    }
  }

  Future<void> _addProduct() async {
    if (_menu.isEmpty) {
      _show('Add a product to the menu before creating a deal.');
      return;
    }
    final item = await showMenuProductPickerSheet(context, products: _menu);
    if (item == null) return;
    setState(() {
      final index = _items.indexWhere((row) => row.lineKey == item.lineKey);
      if (index >= 0) {
        _items[index] = _items[index].copyWith(
          quantity: _items[index].quantity + 1,
        );
      } else {
        _items.add(item);
      }
    });
  }

  void _changeQty(int index, int delta) {
    setState(() {
      final next = _items[index].quantity + delta;
      if (next <= 0) {
        _items.removeAt(index);
      } else {
        _items[index] = _items[index].copyWith(quantity: next);
      }
    });
  }

  Future<void> _openCoverage() async {
    await ref.read(appControllerProvider.notifier).refreshMerchant();
    if (!mounted) return;
    await context.push('/merchant/areas');
    await ref.read(appControllerProvider.notifier).refreshMerchant();
    final areas = await _deals.listDeliveryAreas();
    if (!mounted) return;
    setState(() {
      _areas = areas;
      _selectedAreaIds.removeWhere(
        (id) => areas.every((area) => area.id != id || !area.covered),
      );
      for (final area in areas.where((area) => area.covered)) {
        _selectedAreaIds.add(area.id);
      }
    });
  }

  Future<void> _publish() async {
    if (!_formKey.currentState!.validate()) return;
    if (_items.isEmpty) {
      _show('Add at least one menu item to this deal.');
      return;
    }
    if (_selectedAreaIds.isEmpty) {
      _show('Select at least one delivery area.');
      return;
    }
    if (!_priceOk) {
      _show('Deal price must be lower than the original item total.');
      return;
    }
    setState(() => _publishing = true);
    try {
      String? imageUrl;
      if (_bannerBytes != null) {
        final merchantId =
            ref.read(appControllerProvider).account?.merchantId ??
            ref.read(appControllerProvider).merchantProfile?.id ??
            '';
        imageUrl = await _uploads.uploadDealBanner(
          bytes: _bannerBytes!,
          merchantId: merchantId,
        );
      }
      await _deals.createDeal(
        title: _title.text,
        description: _description.text,
        imageUrl: imageUrl,
        dealPrice: _parsedDealPrice,
        items: _items,
        areaIds: _selectedAreaIds.toList(),
      );
      await ref.read(appControllerProvider.notifier).refreshMerchant();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Deal submitted for Super Admin approval.'),
        ),
      );
      context.pop(true);
    } catch (error) {
      _show(_deals.friendlyError(error));
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  void _show(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _clearForm() {
    setState(() {
      _title.clear();
      _description.clear();
      _dealPrice.clear();
      _items.clear();
      _bannerBytes = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final popup = DealFormLayout.isPopup(MediaQuery.sizeOf(context).width);
    return DealPopupFrame(child: _formScaffold(popup: popup));
  }

  Widget _formScaffold({required bool popup}) {
    return Scaffold(
      backgroundColor: BfcColors.white,
      appBar: AppBar(
        backgroundColor: BfcColors.white,
        foregroundColor: BfcColors.charcoal,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(popup ? Icons.close : Icons.arrow_back_ios_new, size: 18),
          onPressed: () => context.pop(),
        ),
        title: const Text(
          'Create New Deal',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'clear') _clearForm();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'clear', child: Text('Clear form')),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              TextButton(
                onPressed: _publishing ? null : () => context.pop(),
                child: const Text(
                  'Cancel',
                  style: TextStyle(
                    color: _dealRed,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: _dealRed,
                    disabledBackgroundColor: const Color(0xFFFDA4AF),
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _publishing || !_priceOk ? null : _publish,
                  child: _publishing
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Publish Deal',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _dealRed))
          : _loadError != null
          ? Center(child: Text(_loadError!))
          : Form(
              key: _formKey,
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  24 + MediaQuery.viewInsetsOf(context).bottom,
                ),
                children: [
                  _bannerCard(),
                  const SizedBox(height: 18),
                  _sectionTitle('Basic Information'),
                  const SizedBox(height: 10),
                  _infoCard(),
                  const SizedBox(height: 18),
                  _itemsCard(),
                  const SizedBox(height: 18),
                  _pricingCard(),
                  const SizedBox(height: 18),
                  _areasCard(),
                ],
              ),
            ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
    );
  }

  Widget _bannerCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Deal Banner Image'),
        const SizedBox(height: 10),
        InkWell(
          onTap: _pickBanner,
          borderRadius: BorderRadius.circular(16),
          child: CustomPaint(
            painter: const _DashedRRectPainter(color: _dealBorder, radius: 16),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const Icon(Icons.add_a_photo_outlined, color: _dealRed),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Upload Deal Photo (16:9 recommended, max 5MB)',
                      style: TextStyle(color: BfcColors.mutedText),
                    ),
                  ),
                  if (_bannerBytes != null)
                    Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.memory(
                            _bannerBytes!,
                            width: 72,
                            height: 48,
                            fit: BoxFit.cover,
                          ),
                        ),
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: _dealRed,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: const Text(
                              'Edit',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _infoCard() {
    return _card(
      child: Column(
        children: [
          TextFormField(
            controller: _title,
            decoration: _input('Deal Title', 'e.g., Mega Zinger Feast'),
            validator: (value) {
              if ((value ?? '').trim().length < 3) {
                return 'Enter a deal title with at least 3 characters.';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _description,
            minLines: 2,
            maxLines: 3,
            decoration: _input(
              'Short Description',
              'e.g., 2 Zinger Burgers, 1 Large Fries & 1.5L Drink',
            ),
          ),
        ],
      ),
    );
  }

  Widget _itemsCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Deal Items'),
          const Text(
            'Add menu items included in this deal',
            style: TextStyle(color: BfcColors.mutedText, fontSize: 12),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < _items.length; i++) ...[
            _itemRow(i),
            const SizedBox(height: 10),
          ],
          InkWell(
            onTap: _addProduct,
            borderRadius: BorderRadius.circular(12),
            child: CustomPaint(
              painter: const _DashedRRectPainter(color: _dealRed, radius: 12),
              child: const SizedBox(
                width: double.infinity,
                height: 46,
                child: Center(
                  child: Text(
                    '+ Add Product from Menu',
                    style: TextStyle(
                      color: _dealRed,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _itemRow(int index) {
    final item = _items[index];
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 48,
            height: 48,
            child: FoodImage(
              visualKind: item.productName,
              imageUrl: item.imageUrl,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.productName,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  item.variantLabel,
                  style: const TextStyle(
                    color: BfcColors.mutedText,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        _qtyButton(Icons.remove, () => _changeQty(index, -1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            '${item.quantity}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        _qtyButton(Icons.add, () => _changeQty(index, 1)),
      ],
    );
  }

  Widget _qtyButton(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: 28,
        height: 28,
        decoration: const BoxDecoration(
          color: _dealRed,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Colors.white, size: 16),
      ),
    );
  }

  Widget _pricingCard() {
    final savings = dealSavingsPkr(_originalValue, _parsedDealPrice);
    final percent = dealDiscountPercent(_originalValue, _parsedDealPrice);
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Pricing'),
          const SizedBox(height: 10),
          const Text(
            'Original Value',
            style: TextStyle(color: BfcColors.mutedText, fontSize: 12),
          ),
          Text(
            formatDealPkr(_originalValue),
            style: const TextStyle(
              decoration: TextDecoration.lineThrough,
              color: BfcColors.mutedText,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _dealPrice,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: _input('Deal Price (PKR)', '1,299'),
            validator: (value) {
              final price = int.tryParse((value ?? '').trim()) ?? 0;
              if (price <= 0) return 'Enter a deal price above zero.';
              return null;
            },
          ),
          const SizedBox(height: 10),
          if (_originalValue > 0 && _parsedDealPrice > 0 && _priceOk)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.local_offer,
                    color: Color(0xFF059669),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Save ${formatDealPkr(savings)} ($percent% OFF)',
                      style: const TextStyle(
                        color: Color(0xFF059669),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (_parsedDealPrice > 0 && _originalValue > 0)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Deal price must be lower than the original item total.',
                style: TextStyle(
                  color: Color(0xFFC2410C),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _areasCard() {
    final covered = _areas.where((area) => area.covered).toList();
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Delivery Areas'),
          const Text(
            'Where this deal will be available',
            style: TextStyle(color: BfcColors.mutedText, fontSize: 12),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final area in covered)
                ChoiceChip(
                  label: Text(
                    _selectedAreaIds.contains(area.id)
                        ? '${area.label} ✓'
                        : area.label,
                  ),
                  selected: _selectedAreaIds.contains(area.id),
                  onSelected: (selected) {
                    setState(() {
                      if (selected) {
                        _selectedAreaIds.add(area.id);
                      } else {
                        _selectedAreaIds.remove(area.id);
                      }
                    });
                  },
                  selectedColor: _dealRed,
                  backgroundColor: const Color(0xFFF1F5F9),
                  labelStyle: TextStyle(
                    color: _selectedAreaIds.contains(area.id)
                        ? Colors.white
                        : BfcColors.charcoal,
                    fontWeight: FontWeight.w700,
                  ),
                  side: BorderSide.none,
                  showCheckmark: false,
                ),
              ActionChip(
                label: const Text('+ Add more areas'),
                onPressed: _openCoverage,
                backgroundColor: BfcColors.white,
                side: const BorderSide(color: _dealBorder),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: BfcColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _dealBorder),
      ),
      child: child,
    );
  }

  InputDecoration _input(String label, String hint) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: _dealMuted,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _dealBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _dealBorder),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({required this.color, required this.radius});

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
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    const dash = 6.0;
    const gap = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = distance + dash > metric.length
            ? metric.length
            : distance + dash;
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.radius != radius;
  }
}
