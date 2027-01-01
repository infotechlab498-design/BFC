import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/location/device_location.dart';
import '../../core/location/place_search.dart';
import '../../core/theme/bfc_colors.dart';
import '../../core/theme/bfc_responsive.dart';
import '../../domain/models/bfc_models.dart';

const merchantAreaRadiusMinKm = 0.5;
const merchantAreaRadiusMaxKm = 30.0;
const merchantAreaRadiusDefaultKm = 7.0;

double clampMerchantDeliveryRadius(double value) {
  if (value.isNaN || value.isInfinite) return merchantAreaRadiusDefaultKm;
  final stepped = (value * 2).round() / 2;
  if (stepped < merchantAreaRadiusMinKm) return merchantAreaRadiusMinKm;
  if (stepped > merchantAreaRadiusMaxKm) return merchantAreaRadiusMaxKm;
  return stepped;
}

class MerchantAreaDraft {
  const MerchantAreaDraft({
    required this.name,
    required this.city,
    required this.displayLabel,
    required this.latitude,
    required this.longitude,
    required this.radiusKm,
    required this.usedShopLocation,
    this.shopLatitude,
    this.shopLongitude,
  });

  final String name;
  final String city;
  final String displayLabel;
  final double latitude;
  final double longitude;
  final double radiusKm;
  final bool usedShopLocation;
  final double? shopLatitude;
  final double? shopLongitude;
}

class MerchantAreaCoverageTile extends StatelessWidget {
  const MerchantAreaCoverageTile({
    super.key,
    required this.area,
    required this.onSelected,
    required this.onEditRadius,
    this.activeColor,
  });

  final MerchantDeliveryAreaChoice area;
  final ValueChanged<bool> onSelected;
  final VoidCallback onEditRadius;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    final radiusLabel = area.radiusKm == null
        ? 'Set radius'
        : '${area.radiusKm!.toStringAsFixed(1)} km';
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      title: Text(area.label),
      subtitle: Text(
        area.selected && area.radiusKm != null
            ? 'This kitchen delivers within ${area.radiusKm!.toStringAsFixed(1)} km'
            : 'Enable this area, then set this kitchen’s radius.',
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (area.selected)
            TextButton(onPressed: onEditRadius, child: Text(radiusLabel)),
          Checkbox(
            value: area.selected,
            activeColor: activeColor,
            onChanged: (value) => onSelected(value == true),
          ),
        ],
      ),
      onTap: () => onSelected(!area.selected),
    );
  }
}

String cityFromMerchantAddress(String address) {
  final text = address.toLowerCase();
  for (final city in const [
    'Rawalpindi',
    'Islamabad',
    'Lahore',
    'Karachi',
    'Peshawar',
    'Multan',
    'Faisalabad',
  ]) {
    if (text.contains(city.toLowerCase())) return city;
  }
  return '';
}

String merchantAreaFriendlyError(Object error) {
  final text = '$error';
  final lower = text.toLowerCase();
  if (lower.contains('pgrst202') ||
      lower.contains('could not find the function') ||
      lower.contains('schema cache')) {
    return 'Delivery areas cannot be saved until the kitchen area functions are installed on the server.';
  }
  if (text.contains('AREA_NAME_REQUIRED')) {
    return 'Enter the area name.';
  }
  if (text.contains('AREA_CITY_REQUIRED')) {
    return 'Enter the city.';
  }
  if (text.contains('AREA_LOCATION_REQUIRED') ||
      text.contains('SHOP_LOCATION_REQUIRED')) {
    return 'Select the shop location or search another location.';
  }
  if (text.contains('AREA_RADIUS_INVALID')) {
    return 'Set the delivery radius between 0.5 and 30 km.';
  }
  if (text.contains('AUTH_REQUIRED')) {
    return 'Please sign in again to add a delivery area.';
  }
  if (text.contains('MERCHANT_ONLY')) {
    return 'Only an active merchant kitchen can add a delivery area.';
  }
  if (text.contains('This kitchen is not active.')) {
    return 'This kitchen is not active.';
  }
  return text
      .replaceFirst('PostgrestException(message: ', '')
      .replaceFirst('Exception: ', '')
      .replaceFirst('Bad state: ', '')
      .split(', code:')
      .first
      .trim();
}

String previewMerchantAreaId(String city, String name) {
  String slug(String value) => value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  final citySlug = slug(city);
  final nameSlug = slug(name);
  if (citySlug.isEmpty && nameSlug.isEmpty) return 'Generated after save';
  return 'area_${citySlug.isEmpty ? 'city' : citySlug}_${nameSlug.isEmpty ? 'area' : nameSlug}';
}

Future<MerchantAreaDraft?> promptMerchantAddAreaForm(
  BuildContext context, {
  String initialCity = '',
  double? shopLatitude,
  double? shopLongitude,
  String shopAddress = '',
  double initialRadiusKm = merchantAreaRadiusDefaultKm,
  PlaceSearchService? search,
  DeviceLocationService? location,
}) {
  return showDialog<MerchantAreaDraft>(
    context: context,
    builder: (context) => MerchantAddAreaDialog(
      initialCity: initialCity,
      shopLatitude: shopLatitude,
      shopLongitude: shopLongitude,
      shopAddress: shopAddress,
      initialRadiusKm: initialRadiusKm,
      search: search,
      location: location,
    ),
  );
}

class MerchantAddAreaDialog extends StatefulWidget {
  const MerchantAddAreaDialog({
    super.key,
    this.initialCity = '',
    this.shopLatitude,
    this.shopLongitude,
    this.shopAddress = '',
    this.initialRadiusKm = merchantAreaRadiusDefaultKm,
    this.search,
    this.location,
  });

  final String initialCity;
  final double? shopLatitude;
  final double? shopLongitude;
  final String shopAddress;
  final double initialRadiusKm;
  final PlaceSearchService? search;
  final DeviceLocationService? location;

  @override
  State<MerchantAddAreaDialog> createState() => _MerchantAddAreaDialogState();
}

enum _AreaPinSource { shop, search }

class _MerchantAddAreaDialogState extends State<MerchantAddAreaDialog> {
  late final PlaceSearchService _search = widget.search ?? PlaceSearchService();
  late final DeviceLocationService _location =
      widget.location ?? DeviceLocationService();
  late final TextEditingController _name;
  late final TextEditingController _city;
  late final TextEditingController _locationQuery;
  Timer? _debounce;
  List<PlaceSuggestion> _suggestions = const [];
  PlaceSuggestion? _selected;
  late _AreaPinSource _pinSource;
  late double _radiusKm;
  double? _shopLatitude;
  double? _shopLongitude;
  String _shopAddress = '';
  bool _searching = false;
  bool _capturingShop = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController();
    _city = TextEditingController(
      text: widget.initialCity.trim().isEmpty
          ? 'Rawalpindi'
          : widget.initialCity,
    );
    _locationQuery = TextEditingController();
    _radiusKm = clampMerchantDeliveryRadius(widget.initialRadiusKm);
    _shopLatitude = widget.shopLatitude;
    _shopLongitude = widget.shopLongitude;
    _shopAddress = widget.shopAddress.trim();
    _pinSource = _hasShopLocation ? _AreaPinSource.shop : _AreaPinSource.search;
    if (_pinSource == _AreaPinSource.shop) {
      _applyShopPin();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _name.dispose();
    _city.dispose();
    _locationQuery.dispose();
    super.dispose();
  }

  bool get _hasShopLocation => _shopLatitude != null && _shopLongitude != null;

  String get _shopLabel =>
      _shopAddress.isEmpty ? 'Shop location' : _shopAddress;

  void _applyShopPin() {
    if (!_hasShopLocation) return;
    _selected = PlaceSuggestion(
      label: _shopLabel,
      name: _name.text.trim().isEmpty ? 'Shop location' : _name.text.trim(),
      city: _city.text.trim(),
      latitude: _shopLatitude!,
      longitude: _shopLongitude!,
    );
    _locationQuery.text = _shopLabel;
    _suggestions = const [];
  }

  void _selectShopLocation() {
    setState(() {
      _pinSource = _AreaPinSource.shop;
      _error = null;
      if (_hasShopLocation) {
        _applyShopPin();
      } else {
        _selected = null;
      }
    });
  }

  void _selectSearchLocation() {
    setState(() {
      _pinSource = _AreaPinSource.search;
      _error = null;
      if (_selected != null &&
          _hasShopLocation &&
          _selected!.latitude == _shopLatitude &&
          _selected!.longitude == _shopLongitude) {
        _selected = null;
        _locationQuery.clear();
      }
    });
  }

  Future<void> _captureShopLocation() async {
    setState(() {
      _capturingShop = true;
      _error = null;
    });
    try {
      final fix = await _location.capture();
      if (!mounted) return;
      setState(() {
        _shopLatitude = fix.latitude;
        _shopLongitude = fix.longitude;
        if (fix.label.trim().isNotEmpty) _shopAddress = fix.label.trim();
        _pinSource = _AreaPinSource.shop;
        _applyShopPin();
        _capturingShop = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _capturingShop = false;
        _error = '$error'.replaceFirst('Bad state: ', '');
      });
    }
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    if (_selected != null && value.trim() != _selected!.label) {
      setState(() => _selected = null);
    }
    if (value.trim().length < 3) {
      setState(() {
        _suggestions = const [];
        _searching = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    _debounce = Timer(
      const Duration(milliseconds: 350),
      () => _runSearch(value),
    );
  }

  Future<void> _runSearch(String value) async {
    try {
      final results = await _search.suggest(
        value,
        city: _city.text,
        hint: _name.text,
      );
      if (!mounted || _locationQuery.text.trim() != value.trim()) return;
      setState(() {
        _suggestions = results;
        _searching = false;
        _error = results.isEmpty ? 'No matching locations found.' : null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _suggestions = const [];
        _error = friendlyPlaceSearchError(error);
      });
    }
  }

  void _pick(PlaceSuggestion suggestion) {
    setState(() {
      _pinSource = _AreaPinSource.search;
      _selected = suggestion;
      _locationQuery.text = suggestion.label;
      _suggestions = const [];
      _error = null;
      if (_name.text.trim().isEmpty) _name.text = suggestion.name;
      if (_city.text.trim().isEmpty && suggestion.city.isNotEmpty) {
        _city.text = suggestion.city;
      }
    });
  }

  void _save() {
    final name = _name.text.trim();
    final city = _city.text.trim();
    if (name.length < 2) {
      setState(() => _error = 'Enter the area name.');
      return;
    }
    if (city.length < 2) {
      setState(() => _error = 'Enter the city.');
      return;
    }
    if (_pinSource == _AreaPinSource.shop && !_hasShopLocation) {
      setState(
        () => _error = 'Select the shop location before adding this area.',
      );
      return;
    }
    final selected = _selected;
    if (selected == null) {
      setState(
        () => _error = _pinSource == _AreaPinSource.shop
            ? 'Select the shop location.'
            : 'Search and select the exact area location.',
      );
      return;
    }
    final radius = clampMerchantDeliveryRadius(_radiusKm);
    Navigator.pop(
      context,
      MerchantAreaDraft(
        name: name,
        city: city,
        displayLabel: '$name, $city',
        latitude: selected.latitude,
        longitude: selected.longitude,
        radiusKm: radius,
        usedShopLocation: _pinSource == _AreaPinSource.shop,
        shopLatitude: _shopLatitude,
        shopLongitude: _shopLongitude,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;
    final previewId = previewMerchantAreaId(_city.text, _name.text);
    return AlertDialog(
      title: const Text('Add delivery area'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      content: SizedBox(
        width: BfcResponsive.clampDialogWidth(context, 460),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(
                    labelText: 'Area name',
                    hintText: 'e.g., Bahria Town Phase 8',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                TextField(
                  controller: _city,
                  decoration: const InputDecoration(labelText: 'City'),
                  onChanged: (_) {
                    setState(() {});
                    if (_pinSource == _AreaPinSource.search &&
                        _locationQuery.text.trim().length >= 3) {
                      _onQueryChanged(_locationQuery.text);
                    }
                  },
                ),
                const SizedBox(height: 8),
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Area ID',
                    helperText:
                        'Generated automatically when the area is saved.',
                  ),
                  child: Text(
                    previewId,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Shop location',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Use shop location'),
                      selected: _pinSource == _AreaPinSource.shop,
                      onSelected: (_) => _selectShopLocation(),
                    ),
                    ChoiceChip(
                      label: const Text('Search another location'),
                      selected: _pinSource == _AreaPinSource.search,
                      onSelected: (_) => _selectSearchLocation(),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_pinSource == _AreaPinSource.shop) ...[
                  if (_hasShopLocation)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: BfcColors.successSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Selected shop: $_shopLabel',
                        style: const TextStyle(color: BfcColors.success),
                      ),
                    )
                  else
                    const Text(
                      'This kitchen has no saved shop pin yet. Capture the current kitchen location to deliver from the shop.',
                      style: TextStyle(
                        color: BfcColors.mutedText,
                        fontSize: 12,
                      ),
                    ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _capturingShop ? null : _captureShopLocation,
                    icon: _capturingShop
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.my_location),
                    label: Text(
                      _hasShopLocation
                          ? 'Update shop GPS location'
                          : 'Use current kitchen GPS location',
                    ),
                  ),
                ] else ...[
                  TextField(
                    controller: _locationQuery,
                    onChanged: _onQueryChanged,
                    decoration: InputDecoration(
                      labelText: 'Search location',
                      hintText: 'Type a street, sector, or area',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searching
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          : const Icon(Icons.place_outlined),
                    ),
                  ),
                  if (_suggestions.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 180),
                      child: Material(
                        color: BfcColors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: const BorderSide(color: BfcColors.border),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: _suggestions.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final suggestion = _suggestions[index];
                            return ListTile(
                              dense: true,
                              leading: const Icon(
                                Icons.place_outlined,
                                color: BfcColors.red,
                              ),
                              title: Text(suggestion.label),
                              onTap: () => _pick(suggestion),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ],
                if (_selected != null &&
                    _pinSource == _AreaPinSource.search) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: BfcColors.successSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Selected: ${_selected!.label}',
                      style: const TextStyle(color: BfcColors.success),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Delivery radius',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      '${_radiusKm.toStringAsFixed(1)} km',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: BfcColors.redDark,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _radiusKm,
                  min: merchantAreaRadiusMinKm,
                  max: merchantAreaRadiusMaxKm,
                  divisions: 59,
                  label: '${_radiusKm.toStringAsFixed(1)} km',
                  activeColor: BfcColors.red,
                  onChanged: (value) {
                    setState(() {
                      _radiusKm = clampMerchantDeliveryRadius(value);
                      _error = null;
                    });
                  },
                ),
                const Text(
                  'This radius belongs to this kitchen only. Another kitchen can cover the same area with a different distance.',
                  style: TextStyle(color: BfcColors.mutedText, fontSize: 12),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(color: BfcColors.redDark),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Add area')),
      ],
    );
  }
}

Future<double?> promptMerchantAreaRadius(
  BuildContext context, {
  required String areaLabel,
  required double initialRadiusKm,
}) {
  return showDialog<double>(
    context: context,
    builder: (context) => _MerchantAreaRadiusDialog(
      areaLabel: areaLabel,
      initialRadiusKm: initialRadiusKm,
    ),
  );
}

class _MerchantAreaRadiusDialog extends StatefulWidget {
  const _MerchantAreaRadiusDialog({
    required this.areaLabel,
    required this.initialRadiusKm,
  });

  final String areaLabel;
  final double initialRadiusKm;

  @override
  State<_MerchantAreaRadiusDialog> createState() =>
      _MerchantAreaRadiusDialogState();
}

class _MerchantAreaRadiusDialogState extends State<_MerchantAreaRadiusDialog> {
  late double _radiusKm = clampMerchantDeliveryRadius(widget.initialRadiusKm);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Kitchen delivery radius'),
      content: SizedBox(
        width: BfcResponsive.clampDialogWidth(context, 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.areaLabel),
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Delivery radius',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  '${_radiusKm.toStringAsFixed(1)} km',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: BfcColors.redDark,
                  ),
                ),
              ],
            ),
            Slider(
              value: _radiusKm,
              min: merchantAreaRadiusMinKm,
              max: merchantAreaRadiusMaxKm,
              divisions: 59,
              label: '${_radiusKm.toStringAsFixed(1)} km',
              activeColor: BfcColors.red,
              onChanged: (value) {
                setState(() => _radiusKm = clampMerchantDeliveryRadius(value));
              },
            ),
            const Text(
              'This distance applies only to this kitchen. Other kitchens can keep a different radius for the same area.',
              style: TextStyle(color: BfcColors.mutedText, fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _radiusKm),
          child: const Text('Save radius'),
        ),
      ],
    );
  }
}
