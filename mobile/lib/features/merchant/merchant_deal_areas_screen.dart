import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/bfc_colors.dart';
import '../../state/app_controller.dart';
import 'deal_form_layout.dart';
import 'merchant_add_area_dialog.dart';

class MerchantDealAreasScreen extends ConsumerWidget {
  const MerchantDealAreasScreen({super.key});

  Future<void> _addArea(BuildContext context, WidgetRef ref) async {
    final city = cityFromMerchantAddress(
      ref.read(appControllerProvider).merchantProfile?.address ?? '',
    );
    final profile = ref.read(appControllerProvider).merchantProfile;
    final draft = await promptMerchantAddAreaForm(
      context,
      initialCity: city,
      shopLatitude: profile?.lat,
      shopLongitude: profile?.lng,
      shopAddress: profile?.address ?? '',
      initialRadiusKm: profile?.maxDeliveryRadiusKm ?? 7,
    );
    if (draft == null) return;
    try {
      final repo = ref.read(bfcRepositoryProvider);
      final created = await repo.createMerchantDeliveryArea(
        name: draft.name,
        city: draft.city,
        displayLabel: draft.displayLabel,
        latitude: draft.latitude,
        longitude: draft.longitude,
        radiusKm: draft.radiusKm,
      );
      final shopLat =
          draft.shopLatitude ??
          (draft.usedShopLocation ? draft.latitude : null);
      final shopLng =
          draft.shopLongitude ??
          (draft.usedShopLocation ? draft.longitude : null);
      if (shopLat != null && shopLng != null) {
        await repo.updateMerchantShopCoverage(
          latitude: shopLat,
          longitude: shopLng,
        );
      }
      await ref.read(appControllerProvider.notifier).refreshMerchant();
      if (!context.mounted) return;
      final reused = created['reused'] == true;
      final id = '${created['id'] ?? ''}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            reused
                ? 'This area already exists. It is now enabled for your kitchen.'
                : 'Delivery area added${id.isEmpty ? '' : ' as $id'}.',
          ),
        ),
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(merchantAreaFriendlyError(error))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final areas = ref.watch(appControllerProvider).merchantAreas;
    return DealPopupFrame(
      child: Scaffold(
        backgroundColor: BfcColors.white,
        appBar: AppBar(
          backgroundColor: BfcColors.white,
          foregroundColor: BfcColors.charcoal,
          elevation: 0,
          title: const Text(
            'Delivery Coverage',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          actions: [
            if (MediaQuery.sizeOf(context).width < 400)
              IconButton(
                tooltip: 'Add area',
                onPressed: () => _addArea(context, ref),
                icon: const Icon(Icons.add_location_alt_outlined),
              )
            else
              TextButton.icon(
                onPressed: () => _addArea(context, ref),
                icon: const Icon(Icons.add_location_alt_outlined),
                label: const Text('Add area'),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Select every area this kitchen will deliver to. Deals can only be published in enabled areas. Each kitchen keeps its own radius for a shared area.',
              style: TextStyle(color: BfcColors.mutedText),
            ),
            const SizedBox(height: 8),
            if (areas.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: Text(
                  'No delivery areas are listed yet. Add an area before publishing a deal.',
                  textAlign: TextAlign.center,
                ),
              )
            else
              for (final area in areas)
                MerchantAreaCoverageTile(
                  area: area,
                  activeColor: const Color(0xFFE11D48),
                  onEditRadius: () async {
                    final radius = await promptMerchantAreaRadius(
                      context,
                      areaLabel: area.label,
                      initialRadiusKm: area.radiusKm ?? 7,
                    );
                    if (radius == null || !context.mounted) return;
                    try {
                      await ref
                          .read(bfcRepositoryProvider)
                          .saveMerchantAreaRadius(
                            areaId: area.id,
                            radiusKm: radius,
                          );
                      await ref
                          .read(appControllerProvider.notifier)
                          .refreshMerchant();
                    } catch (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(merchantAreaFriendlyError(error)),
                          ),
                        );
                      }
                    }
                  },
                  onSelected: (selectedValue) async {
                    final selected = [
                      for (final item in areas)
                        if (item.id == area.id ? selectedValue : item.selected)
                          item.id,
                    ];
                    try {
                      await ref
                          .read(bfcRepositoryProvider)
                          .saveMerchantDeliveryAreas(selected);
                      await ref
                          .read(appControllerProvider.notifier)
                          .refreshMerchant();
                    } catch (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text('$error')));
                      }
                    }
                  },
                ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFE11D48),
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: () => context.pop(true),
              child: const Text('Done'),
            ),
          ),
        ),
      ),
    );
  }
}
