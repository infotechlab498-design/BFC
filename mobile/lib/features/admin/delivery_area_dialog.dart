import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/location/place_search.dart';
import '../../core/theme/bfc_colors.dart';

class DeliveryAreaDraft {
  const DeliveryAreaDraft({
    required this.id,
    required this.city,
    required this.name,
    required this.displayLabel,
    required this.latitude,
    required this.longitude,
  });

  final String id;
  final String city;
  final String name;
  final String displayLabel;
  final double latitude;
  final double longitude;
}

Future<DeliveryAreaDraft?> promptDeliveryAreaForm(
  BuildContext context, {
  Map<String, dynamic>? row,
  PlaceSearchService? search,
}) {
  return showDialog<DeliveryAreaDraft>(
    context: context,
    builder: (context) => DeliveryAreaDialog(row: row, search: search),
  );
}

class DeliveryAreaDialog extends StatefulWidget {
  const DeliveryAreaDialog({super.key, this.row, this.search});

  final Map<String, dynamic>? row;
  final PlaceSearchService? search;

  @override
  State<DeliveryAreaDialog> createState() => _DeliveryAreaDialogState();
}

class _DeliveryAreaDialogState extends State<DeliveryAreaDialog> {
  late final PlaceSearchService _search = widget.search ?? PlaceSearchService();
  late final TextEditingController _id;
  late final TextEditingController _city;
  late final TextEditingController _name;
  late final TextEditingController _label;
  late final TextEditingController _location;
  Timer? _debounce;
  List<PlaceSuggestion> _suggestions = const [];
  PlaceSuggestion? _selected;
  bool _searching = false;
  String? _error;

  bool get _editing => widget.row != null;

  @override
  void initState() {
    super.initState();
    final row = widget.row ?? const <String, dynamic>{};
    _id = TextEditingController(text: '${row['id'] ?? ''}');
    _city = TextEditingController(text: '${row['city'] ?? 'Rawalpindi'}');
    _name = TextEditingController(text: '${row['name'] ?? ''}');
    _label = TextEditingController(text: '${row['display_label'] ?? ''}');
    final lat = (row['center_lat'] as num?)?.toDouble();
    final lng = (row['center_lng'] as num?)?.toDouble();
    if (lat != null && lng != null) {
      _selected = PlaceSuggestion(
        label: '${row['display_label'] ?? row['name'] ?? 'Saved location'}',
        name: '${row['name'] ?? ''}',
        city: '${row['city'] ?? ''}',
        latitude: lat,
        longitude: lng,
      );
    }
    _location = TextEditingController(text: _selected?.label ?? '');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _id.dispose();
    _city.dispose();
    _name.dispose();
    _label.dispose();
    _location.dispose();
    super.dispose();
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
      if (!mounted || _location.text.trim() != value.trim()) return;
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
      _selected = suggestion;
      _location.text = suggestion.label;
      _suggestions = const [];
      _error = null;
      if (_name.text.trim().isEmpty) _name.text = suggestion.name;
      if (suggestion.city.isNotEmpty) _city.text = suggestion.city;
      if (_label.text.trim().isEmpty) {
        _label.text = suggestion.city.isEmpty
            ? suggestion.name
            : '${suggestion.name}, ${suggestion.city}';
      }
    });
  }

  void _save() {
    final city = _city.text.trim();
    final name = _name.text.trim();
    final selected = _selected;
    if (city.length < 2 || name.length < 2) {
      setState(() => _error = 'Enter the city and area name.');
      return;
    }
    if (selected == null) {
      setState(() => _error = 'Search and pick the exact area location.');
      return;
    }
    Navigator.pop(
      context,
      DeliveryAreaDraft(
        id: _id.text.trim(),
        city: city,
        name: name,
        displayLabel: _label.text.trim().isEmpty
            ? '$name, $city'
            : _label.text.trim(),
        latitude: selected.latitude,
        longitude: selected.longitude,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.62;
    return AlertDialog(
      title: Text(_editing ? 'Edit delivery area' : 'Add delivery area'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      content: SizedBox(
        width: 460,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _id,
                  decoration: const InputDecoration(labelText: 'Area id'),
                ),
                TextField(
                  controller: _city,
                  decoration: const InputDecoration(labelText: 'City'),
                  onChanged: (_) {
                    if (_location.text.trim().length >= 3) {
                      _onQueryChanged(_location.text);
                    }
                  },
                ),
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                TextField(
                  controller: _label,
                  decoration: const InputDecoration(labelText: 'Display label'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _location,
                  onChanged: _onQueryChanged,
                  decoration: InputDecoration(
                    labelText: 'Search exact location',
                    hintText: 'Type an area or paste latitude, longitude',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searching
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : const Icon(Icons.place_outlined),
                  ),
                ),
                if (_selected != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: BfcColors.successSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Pinned: ${_selected!.label}\n${_selected!.latitude.toStringAsFixed(5)}, ${_selected!.longitude.toStringAsFixed(5)}',
                      style: const TextStyle(color: BfcColors.success),
                    ),
                  ),
                ],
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
                            subtitle: Text(
                              '${suggestion.latitude.toStringAsFixed(5)}, ${suggestion.longitude.toStringAsFixed(5)}',
                            ),
                            onTap: () => _pick(suggestion),
                          );
                        },
                      ),
                    ),
                  ),
                ],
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
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
