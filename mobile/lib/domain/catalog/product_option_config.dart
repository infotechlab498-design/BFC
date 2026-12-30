class ProductOptionChoice {
  const ProductOptionChoice({
    required this.id,
    required this.label,
    this.pricePkr = 0,
  });

  final String id;
  final String label;
  final int pricePkr;

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'price_pkr': pricePkr,
  };

  factory ProductOptionChoice.fromJson(Map<String, dynamic> json) {
    return ProductOptionChoice(
      id: '${json['id'] ?? ''}',
      label: '${json['label'] ?? ''}',
      pricePkr: (json['price_pkr'] as num?)?.toInt() ?? 0,
    );
  }
}

class ProductOptionGroup {
  const ProductOptionGroup({
    required this.id,
    required this.title,
    required this.choices,
    this.required = false,
    this.multi = false,
  });

  final String id;
  final String title;
  final List<ProductOptionChoice> choices;
  final bool required;
  final bool multi;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'required': required,
    'multi': multi,
    'choices': [for (final choice in choices) choice.toJson()],
  };

  factory ProductOptionGroup.fromJson(Map<String, dynamic> json) {
    final raw = json['choices'];
    return ProductOptionGroup(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? ''}',
      required: json['required'] == true,
      multi: json['multi'] == true,
      choices: [
        if (raw is List)
          for (final item in raw)
            if (item is Map)
              ProductOptionChoice.fromJson(Map<String, dynamic>.from(item)),
      ],
    );
  }
}

class ProductOptionConfig {
  const ProductOptionConfig({
    this.profileId = '',
    this.sectionTitle = '',
    this.groups = const [],
  });

  final String profileId;
  final String sectionTitle;
  final List<ProductOptionGroup> groups;

  bool get isEmpty => groups.every((group) => group.choices.isEmpty);

  List<ProductOptionGroup> get visibleGroups => [
    for (final group in groups)
      if (group.choices.isNotEmpty) group,
  ];

  Map<String, dynamic> toJson() => {
    'profile_id': profileId,
    'section_title': sectionTitle,
    'groups': [for (final group in groups) group.toJson()],
  };

  factory ProductOptionConfig.fromJson(Object? raw) {
    if (raw is! Map) return const ProductOptionConfig();
    final json = Map<String, dynamic>.from(raw);
    final groups = json['groups'];
    return ProductOptionConfig(
      profileId: '${json['profile_id'] ?? ''}',
      sectionTitle: '${json['section_title'] ?? ''}',
      groups: [
        if (groups is List)
          for (final item in groups)
            if (item is Map)
              ProductOptionGroup.fromJson(Map<String, dynamic>.from(item)),
      ],
    );
  }
}

class SelectedProductOptions {
  const SelectedProductOptions({this.byGroup = const {}});

  final Map<String, List<String>> byGroup;

  bool isSelected(String groupId, String choiceId) {
    return byGroup[groupId]?.contains(choiceId) ?? false;
  }

  SelectedProductOptions toggle(ProductOptionGroup group, String choiceId) {
    final current = [...(byGroup[group.id] ?? const <String>[])];
    if (group.multi) {
      if (current.contains(choiceId)) {
        current.remove(choiceId);
      } else {
        current.add(choiceId);
      }
    } else if (current.length == 1 &&
        current.first == choiceId &&
        !group.required) {
      current.clear();
    } else {
      current
        ..clear()
        ..add(choiceId);
    }
    return SelectedProductOptions(byGroup: {...byGroup, group.id: current});
  }

  bool satisfies(ProductOptionConfig config) {
    for (final group in config.visibleGroups) {
      if (!group.required) continue;
      final selected = byGroup[group.id] ?? const <String>[];
      if (selected.isEmpty) return false;
    }
    return true;
  }

  int extraPricePkr(ProductOptionConfig config) {
    var total = 0;
    for (final group in config.visibleGroups) {
      final selected = byGroup[group.id] ?? const <String>[];
      for (final choice in group.choices) {
        if (selected.contains(choice.id)) total += choice.pricePkr;
      }
    }
    return total;
  }

  String label(ProductOptionConfig config) {
    final parts = <String>[];
    for (final group in config.visibleGroups) {
      final selected = byGroup[group.id] ?? const <String>[];
      for (final choice in group.choices) {
        if (selected.contains(choice.id)) parts.add(choice.label);
      }
    }
    return parts.join(' · ');
  }

  String get keySuffix {
    final ids = <String>[
      for (final entry in byGroup.entries)
        for (final id in entry.value) '${entry.key}:$id',
    ]..sort();
    return ids.join('|');
  }
}

int productDetailsTotalPkr({
  required int unitPricePkr,
  required int quantity,
  int extraPricePkr = 0,
}) {
  final qty = quantity < 1 ? 1 : quantity;
  return (unitPricePkr + extraPricePkr) * qty;
}
