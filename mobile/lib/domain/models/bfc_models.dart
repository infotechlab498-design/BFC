import '../catalog/product_option_config.dart';

enum UserRole { customer, merchant, rider, superAdmin }

enum ProductSizeOption { half, full, standard }

enum PricingMode { fixed, halfFull, variant }

enum OrderStatus {
  awaitingPayment,
  awaitingAdminApproval,
  placed,
  merchantAccepted,
  preparing,
  readyForPickup,
  riderOffered,
  riderAssigned,
  pickedUp,
  onTheWay,
  delivered,
  cancelled,
  rejected,
  noRiderAvailable,
}

enum CategoryId {
  pizza,
  burgers,
  rolls,
  shawarma,
  chicken,
  fries,
  drinks,
  deals,
}

extension UserRoleX on UserRole {
  String get wire {
    switch (this) {
      case UserRole.customer:
        return 'CUSTOMER';
      case UserRole.merchant:
        return 'MERCHANT';
      case UserRole.rider:
        return 'RIDER';
      case UserRole.superAdmin:
        return 'SUPER_ADMIN';
    }
  }

  static UserRole parse(String? raw) {
    switch ((raw ?? 'CUSTOMER').toUpperCase()) {
      case 'MERCHANT':
        return UserRole.merchant;
      case 'RIDER':
        return UserRole.rider;
      case 'SUPER_ADMIN':
        return UserRole.superAdmin;
      default:
        return UserRole.customer;
    }
  }
}

extension CategoryIdX on CategoryId {
  String get wire => name.toUpperCase();
  String get title {
    switch (this) {
      case CategoryId.pizza:
        return 'Pizza';
      case CategoryId.burgers:
        return 'Burgers';
      case CategoryId.rolls:
        return 'Rolls';
      case CategoryId.shawarma:
        return 'Shawarma';
      case CategoryId.chicken:
        return 'Chicken';
      case CategoryId.fries:
        return 'Fries';
      case CategoryId.drinks:
        return 'Drinks';
      case CategoryId.deals:
        return 'Deals';
    }
  }

  static CategoryId parse(String? raw) {
    final value = (raw ?? 'PIZZA').toUpperCase();
    return CategoryId.values.firstWhere(
      (item) => item.wire == value,
      orElse: () => CategoryId.pizza,
    );
  }
}

extension ProductSizeOptionX on ProductSizeOption {
  String get wire => name.toUpperCase();
  String get label {
    switch (this) {
      case ProductSizeOption.half:
        return 'Half';
      case ProductSizeOption.full:
        return 'Full';
      case ProductSizeOption.standard:
        return 'Standard';
    }
  }

  static ProductSizeOption parse(String? raw) {
    switch ((raw ?? 'STANDARD').toUpperCase()) {
      case 'HALF':
        return ProductSizeOption.half;
      case 'FULL':
        return ProductSizeOption.full;
      default:
        return ProductSizeOption.standard;
    }
  }
}

extension PricingModeX on PricingMode {
  String get wire {
    switch (this) {
      case PricingMode.fixed:
        return 'FIXED';
      case PricingMode.halfFull:
        return 'HALF_FULL';
      case PricingMode.variant:
        return 'VARIANT';
    }
  }

  static PricingMode parse(String? raw) {
    switch ((raw ?? 'FIXED').toUpperCase()) {
      case 'HALF_FULL':
        return PricingMode.halfFull;
      case 'VARIANT':
        return PricingMode.variant;
      default:
        return PricingMode.fixed;
    }
  }
}

extension OrderStatusX on OrderStatus {
  String get wire {
    switch (this) {
      case OrderStatus.awaitingPayment:
        return 'AWAITING_PAYMENT';
      case OrderStatus.awaitingAdminApproval:
        return 'AWAITING_ADMIN_APPROVAL';
      case OrderStatus.placed:
        return 'PLACED';
      case OrderStatus.merchantAccepted:
        return 'MERCHANT_ACCEPTED';
      case OrderStatus.preparing:
        return 'PREPARING';
      case OrderStatus.readyForPickup:
        return 'READY_FOR_PICKUP';
      case OrderStatus.riderOffered:
        return 'RIDER_OFFERED';
      case OrderStatus.riderAssigned:
        return 'RIDER_ASSIGNED';
      case OrderStatus.pickedUp:
        return 'PICKED_UP';
      case OrderStatus.onTheWay:
        return 'ON_THE_WAY';
      case OrderStatus.delivered:
        return 'DELIVERED';
      case OrderStatus.cancelled:
        return 'CANCELLED';
      case OrderStatus.rejected:
        return 'REJECTED';
      case OrderStatus.noRiderAvailable:
        return 'NO_RIDER_AVAILABLE';
    }
  }

  String get label {
    switch (this) {
      case OrderStatus.awaitingPayment:
        return 'Awaiting Payment';
      case OrderStatus.awaitingAdminApproval:
        return 'Pending Approval';
      case OrderStatus.placed:
        return 'Placed';
      case OrderStatus.merchantAccepted:
        return 'Accepted';
      case OrderStatus.preparing:
        return 'Preparing';
      case OrderStatus.readyForPickup:
        return 'Ready';
      case OrderStatus.riderOffered:
        return 'Assigning';
      case OrderStatus.riderAssigned:
        return 'Rider Assigned';
      case OrderStatus.pickedUp:
        return 'Picked Up';
      case OrderStatus.onTheWay:
        return 'On the Way';
      case OrderStatus.delivered:
        return 'Delivered';
      case OrderStatus.cancelled:
        return 'Cancelled';
      case OrderStatus.rejected:
        return 'Rejected';
      case OrderStatus.noRiderAvailable:
        return 'No Rider';
    }
  }

  bool get isTerminal =>
      this == OrderStatus.delivered ||
      this == OrderStatus.cancelled ||
      this == OrderStatus.rejected;

  int get stepIndex {
    switch (this) {
      case OrderStatus.readyForPickup:
      case OrderStatus.riderOffered:
      case OrderStatus.riderAssigned:
      case OrderStatus.pickedUp:
      case OrderStatus.noRiderAvailable:
        return 1;
      case OrderStatus.onTheWay:
        return 2;
      case OrderStatus.delivered:
        return 3;
      default:
        return 0;
    }
  }

  String get subtitle {
    switch (this) {
      case OrderStatus.awaitingPayment:
        return 'Complete payment so we can verify and queue your order.';
      case OrderStatus.awaitingAdminApproval:
        return 'Waiting for BFC Admin approval before kitchen dispatch.';
      case OrderStatus.placed:
        return 'Order received. Waiting for partner kitchen confirmation.';
      case OrderStatus.merchantAccepted:
        return 'Partner kitchen accepted your order.';
      case OrderStatus.preparing:
        return 'Partner kitchen is preparing your food fresh.';
      case OrderStatus.readyForPickup:
        return 'Packed fresh and matching with a nearby rider.';
      case OrderStatus.riderOffered:
        return 'Offering pickup to the nearest available rider.';
      case OrderStatus.riderAssigned:
        return 'A rider is heading to the kitchen for pickup.';
      case OrderStatus.pickedUp:
        return 'Rider has collected your sealed order.';
      case OrderStatus.onTheWay:
        return 'Your order is on the way to your location!';
      case OrderStatus.delivered:
        return 'Delivered safely. Enjoy your meal!';
      case OrderStatus.cancelled:
        return 'This order was cancelled.';
      case OrderStatus.rejected:
        return 'Partner kitchen could not fulfill this order.';
      case OrderStatus.noRiderAvailable:
        return 'Searching for an available rider. Ops notified.';
    }
  }

  static const customerSteps = [
    OrderStatus.preparing,
    OrderStatus.pickedUp,
    OrderStatus.onTheWay,
    OrderStatus.delivered,
  ];

  static OrderStatus parse(String? raw) {
    switch ((raw ?? 'PLACED').toUpperCase()) {
      case 'AWAITING_PAYMENT':
        return OrderStatus.awaitingPayment;
      case 'AWAITING_ADMIN_APPROVAL':
        return OrderStatus.awaitingAdminApproval;
      case 'MERCHANT_ACCEPTED':
        return OrderStatus.merchantAccepted;
      case 'PREPARING':
        return OrderStatus.preparing;
      case 'READY_FOR_PICKUP':
        return OrderStatus.readyForPickup;
      case 'RIDER_OFFERED':
        return OrderStatus.riderOffered;
      case 'RIDER_ASSIGNED':
        return OrderStatus.riderAssigned;
      case 'PICKED_UP':
        return OrderStatus.pickedUp;
      case 'ON_THE_WAY':
        return OrderStatus.onTheWay;
      case 'DELIVERED':
        return OrderStatus.delivered;
      case 'CANCELLED':
        return OrderStatus.cancelled;
      case 'REJECTED':
        return OrderStatus.rejected;
      case 'NO_RIDER_AVAILABLE':
        return OrderStatus.noRiderAvailable;
      default:
        return OrderStatus.placed;
    }
  }
}

class ProductVariantOption {
  const ProductVariantOption({
    required this.id,
    required this.label,
    required this.customerPricePkr,
    this.sizeMeasurement,
    this.sortOrder = 0,
  });

  final String id;
  final String label;
  final int customerPricePkr;
  final String? sizeMeasurement;
  final int sortOrder;
}

class ProductGalleryImage {
  const ProductGalleryImage({
    required this.id,
    this.imageUrl,
    this.fallbackAsset,
    this.isPrimary = false,
    this.sortOrder = 0,
  });

  final String id;
  final String? imageUrl;
  final String? fallbackAsset;
  final bool isPrimary;
  final int sortOrder;
}

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.description,
    required this.visualKind,
    required this.basePricePkr,
    this.originalPricePkr,
    this.halfPricePkr,
    this.fullPricePkr,
    this.rating = 4.7,
    this.prepMinutes = '20-25 min',
    this.isAvailable = true,
    this.isPopular = false,
    this.isRecommended = false,
    this.isBestSeller = false,
    this.badgeLabel,
    this.spiceLevel = 0,
    this.pricingMode = PricingMode.fixed,
    this.halfLabel = 'Half',
    this.fullLabel = 'Full',
    this.isHalfActive = true,
    this.isFullActive = true,
    this.variants = const [],
    this.primaryImageUrl,
    this.galleryImages = const [],
    this.optionConfig = const ProductOptionConfig(),
  });

  final String id;
  final String name;
  final CategoryId categoryId;
  final String description;
  final String visualKind;
  final int basePricePkr;
  final int? originalPricePkr;
  final int? halfPricePkr;
  final int? fullPricePkr;
  final double rating;
  final String prepMinutes;
  final bool isAvailable;
  final bool isPopular;
  final bool isRecommended;
  final bool isBestSeller;
  final String? badgeLabel;
  final int spiceLevel;
  final PricingMode pricingMode;
  final String halfLabel;
  final String fullLabel;
  final bool isHalfActive;
  final bool isFullActive;
  final List<ProductVariantOption> variants;
  final String? primaryImageUrl;
  final List<ProductGalleryImage> galleryImages;
  final ProductOptionConfig optionConfig;

  int? get activeHalfPricePkr => isHalfActive ? halfPricePkr : null;
  int? get activeFullPricePkr => isFullActive ? fullPricePkr : null;
  List<ProductVariantOption> get activeVariants =>
      [...variants]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  bool get hasActiveVariants =>
      pricingMode == PricingMode.variant && activeVariants.isNotEmpty;
  bool get supportsHalfAndFull =>
      !hasActiveVariants &&
      (activeHalfPricePkr != null || activeFullPricePkr != null) &&
      (pricingMode == PricingMode.halfFull ||
          (activeHalfPricePkr != null && activeFullPricePkr != null));
  int get startingPricePkr {
    if (hasActiveVariants) {
      return activeVariants
          .map((item) => item.customerPricePkr)
          .reduce((a, b) => a < b ? a : b);
    }
    if (supportsHalfAndFull) {
      final prices = [activeHalfPricePkr, activeFullPricePkr].whereType<int>();
      return prices.isEmpty
          ? basePricePkr
          : prices.reduce((a, b) => a < b ? a : b);
    }
    return basePricePkr;
  }

  bool get hasMultipleCustomerOptions =>
      hasActiveVariants ||
      [activeHalfPricePkr, activeFullPricePkr].whereType<int>().length >= 2;

  ProductSizeOption get defaultSize {
    if (hasActiveVariants) return ProductSizeOption.standard;
    if (activeHalfPricePkr != null && pricingMode == PricingMode.halfFull) {
      return ProductSizeOption.half;
    }
    if (supportsHalfAndFull) return ProductSizeOption.half;
    return ProductSizeOption.standard;
  }

  int priceForSize(ProductSizeOption size) {
    switch (size) {
      case ProductSizeOption.half:
        return activeHalfPricePkr ?? basePricePkr;
      case ProductSizeOption.full:
        return activeFullPricePkr ?? basePricePkr;
      case ProductSizeOption.standard:
        if (hasActiveVariants) return activeVariants.first.customerPricePkr;
        if (pricingMode == PricingMode.halfFull) {
          return activeHalfPricePkr ?? activeFullPricePkr ?? basePricePkr;
        }
        return basePricePkr;
    }
  }

  int? get discountPercent {
    final original = originalPricePkr;
    if (original == null || original <= basePricePkr) return null;
    return (((original - basePricePkr) * 100) / original).toInt();
  }

  String labelForSize(ProductSizeOption size) {
    switch (size) {
      case ProductSizeOption.half:
        return halfLabel;
      case ProductSizeOption.full:
        return fullLabel;
      case ProductSizeOption.standard:
        return 'Standard';
    }
  }
}

class FoodCategory {
  const FoodCategory({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.visualKind,
    required this.itemCount,
  });

  final CategoryId id;
  final String name;
  final String subtitle;
  final String visualKind;
  final int itemCount;
}

class SpecialOffer {
  const SpecialOffer({
    required this.id,
    required this.title,
    required this.highlightBadge,
    required this.subtitle,
    required this.description,
    required this.visualKind,
    required this.bannerKind,
    required this.originalPricePkr,
    required this.discountedPricePkr,
    required this.expiryLabel,
    required this.promoCode,
    required this.includedItems,
    this.minOrderPkr = 0,
    this.linkedProductId,
  });

  final String id;
  final String title;
  final String highlightBadge;
  final String subtitle;
  final String description;
  final String visualKind;
  final String bannerKind;
  final int originalPricePkr;
  final int discountedPricePkr;
  final String expiryLabel;
  final String promoCode;
  final List<String> includedItems;
  final int minOrderPkr;
  final String? linkedProductId;

  bool isVisibleFor(Iterable<Product> products) {
    final visible = [
      for (final product in products)
        if (product.isAvailable) product,
    ];
    final linked = (linkedProductId ?? '').trim();
    if (linked.isNotEmpty) {
      return visible.any((product) => product.id == linked);
    }
    final haystack = title.toLowerCase();
    if (visible.any((product) => haystack.contains(product.name.toLowerCase()))) {
      return true;
    }
    return !haystack.contains('pizza') &&
        !haystack.contains('burger') &&
        !haystack.contains('deal');
  }

  int get savingsPkr {
    final savings = originalPricePkr - discountedPricePkr;
    return savings < 0 ? 0 : savings;
  }

  int get discountPercent {
    if (originalPricePkr > 0 && discountedPricePkr < originalPricePkr) {
      return (((originalPricePkr - discountedPricePkr) * 100) /
              originalPricePkr)
          .toInt();
    }
    return 0;
  }
}

class CartItem {
  const CartItem({
    required this.key,
    required this.productId,
    required this.name,
    required this.visualKind,
    required this.size,
    required this.unitPricePkr,
    required this.quantity,
    this.isOfferBundle = false,
    this.dealId,
    this.isMerchantDeal = false,
    this.pricingMode = PricingMode.fixed,
    this.variantId,
    this.variantLabel,
    this.sizeMeasurement,
  });

  final String key;
  final String productId;
  final String name;
  final String visualKind;
  final ProductSizeOption size;
  final int unitPricePkr;
  final int quantity;
  final bool isOfferBundle;
  final String? dealId;
  final bool isMerchantDeal;
  final PricingMode pricingMode;
  final String? variantId;
  final String? variantLabel;
  final String? sizeMeasurement;

  int get lineTotalPkr => unitPricePkr * quantity;

  String get optionDisplayLabel {
    final primary = (variantLabel != null && variantLabel!.trim().isNotEmpty)
        ? variantLabel!.trim()
        : size.label;
    final measure = sizeMeasurement?.trim();
    if (measure != null &&
        measure.isNotEmpty &&
        !primary.toLowerCase().contains(measure.toLowerCase())) {
      return '$primary • $measure';
    }
    return primary;
  }

  CartItem copyWith({int? quantity}) {
    return CartItem(
      key: key,
      productId: productId,
      name: name,
      visualKind: visualKind,
      size: size,
      unitPricePkr: unitPricePkr,
      quantity: quantity ?? this.quantity,
      isOfferBundle: isOfferBundle,
      dealId: dealId,
      isMerchantDeal: isMerchantDeal,
      pricingMode: pricingMode,
      variantId: variantId,
      variantLabel: variantLabel,
      sizeMeasurement: sizeMeasurement,
    );
  }

  Map<String, dynamic> toRpcPayload() {
    final resolvedDealId = (dealId != null && dealId!.trim().isNotEmpty)
        ? dealId!.trim()
        : (key.startsWith('deal_') ? key.substring(5).trim() : null);
    final merchantDeal =
        isMerchantDeal || (resolvedDealId != null && resolvedDealId.isNotEmpty);
    final legacyOffer = !merchantDeal && isOfferBundle;
    return {
      'key': key,
      'product_id': productId,
      'size': size.wire,
      'quantity': quantity,
      'is_offer_bundle': legacyOffer,
      'offer_id': legacyOffer ? key.replaceFirst('offer_', '') : null,
      'is_merchant_deal': merchantDeal,
      'deal_id': resolvedDealId,
      'pricing_mode': pricingMode.wire,
      'variant_id': variantId,
      'variant_label': variantLabel,
      'size_measurement': sizeMeasurement,
    };
  }
}

class CustomerOrder {
  const CustomerOrder({
    required this.orderId,
    required this.createdAtLabel,
    required this.items,
    required this.subtotalPkr,
    required this.deliveryFeePkr,
    required this.discountPkr,
    required this.totalPkr,
    required this.deliveryAddress,
    required this.contactPhone,
    required this.paymentMethod,
    required this.status,
    required this.assignedKitchenLabel,
    required this.estimatedDelivery,
    required this.riderName,
    required this.riderCode,
    this.dbOrderUuid,
    this.paymentStatus = 'PENDING',
    this.hasAssignedRider = false,
    this.unpaidRiskFlag = false,
    this.unpaidRiskLabel,
    this.provisionalMerchantWarning,
    this.customerName = '',
    this.deliveryInstructions = '',
    this.areaName = '',
    this.paymentReference = '',
    this.hasPaymentProof = false,
    this.riderPhone = '',
    this.statusHistory = const [],
  });

  final String orderId;
  final String createdAtLabel;
  final List<CartItem> items;
  final int subtotalPkr;
  final int deliveryFeePkr;
  final int discountPkr;
  final int totalPkr;
  final String deliveryAddress;
  final String contactPhone;
  final String paymentMethod;
  final OrderStatus status;
  final String assignedKitchenLabel;
  final String estimatedDelivery;
  final String riderName;
  final String riderCode;
  final String? dbOrderUuid;
  final String paymentStatus;
  final bool hasAssignedRider;
  final bool unpaidRiskFlag;
  final String? unpaidRiskLabel;
  final String? provisionalMerchantWarning;
  final String customerName;
  final String deliveryInstructions;
  final String areaName;
  final String paymentReference;
  final bool hasPaymentProof;
  final String riderPhone;
  final List<Map<String, dynamic>> statusHistory;

  bool get isActive => !status.isTerminal;
  bool get canChatWithRider =>
      status == OrderStatus.onTheWay && hasAssignedRider && dbOrderUuid != null;
  bool get isWaitingForPaymentVerification =>
      paymentMethod.toLowerCase() == 'prepaid' &&
      (unpaidRiskFlag ||
          paymentStatus.toUpperCase() == 'AWAITING_PAYMENT' ||
          paymentStatus.toUpperCase() == 'PENDING_VERIFICATION' ||
          paymentStatus.toUpperCase() == 'PAYMENT_REJECTED');
}

class SavedAddress {
  const SavedAddress({
    required this.id,
    required this.label,
    required this.fullAddress,
    required this.area,
    this.gpsConfirmed = true,
    this.isDefault = false,
    this.areaId,
    this.lat,
    this.lng,
  });

  final String id;
  final String label;
  final String fullAddress;
  final String area;
  final bool gpsConfirmed;
  final bool isDefault;
  final String? areaId;
  final double? lat;
  final double? lng;
}

class CustomerAccount {
  const CustomerAccount({
    required this.fullName,
    required this.email,
    required this.phone,
    this.role = UserRole.customer,
    this.merchantId,
    this.riderId,
    this.userId,
  });

  final String fullName;
  final String email;
  final String phone;
  final UserRole role;
  final String? merchantId;
  final String? riderId;
  final String? userId;
}

class MerchantProfile {
  const MerchantProfile({
    required this.id,
    required this.name,
    required this.publicDisplayLabel,
    required this.address,
    required this.avgPrepMinutes,
    required this.isActive,
    required this.isOpenNow,
    this.acceptingOrders = true,
    this.scheduleConfigured = true,
    this.status = 'ACTIVE',
    this.lat,
    this.lng,
    this.maxDeliveryRadiusKm = 8,
  });

  final String id;
  final String name;
  final String publicDisplayLabel;
  final String address;
  final int avgPrepMinutes;
  final bool isActive;
  final bool isOpenNow;
  final bool acceptingOrders;
  final bool scheduleConfigured;
  final String status;
  final double? lat;
  final double? lng;
  final double maxDeliveryRadiusKm;

  bool get isApproved => status == 'ACTIVE' && isActive;
}

class RiderProfile {
  const RiderProfile({
    required this.id,
    required this.riderCode,
    required this.fullName,
    required this.phone,
    required this.vehicleType,
    required this.isOnline,
    required this.isAvailable,
    this.activeOrderId,
    this.merchantId,
    this.merchantName,
    this.areaLabel,
    this.bikeNumber,
  });

  final String id;
  final String riderCode;
  final String fullName;
  final String phone;
  final String vehicleType;
  final bool isOnline;
  final bool isAvailable;
  final String? activeOrderId;
  final String? merchantId;
  final String? merchantName;
  final String? areaLabel;
  final String? bikeNumber;

  bool get hasAllocatedId {
    final code = riderCode.trim().toUpperCase();
    return code.isNotEmpty && code != 'PENDING';
  }
}

class RiderDeliveryOffer {
  const RiderDeliveryOffer({
    required this.offerId,
    required this.orderId,
    required this.orderCode,
    required this.pickupLabel,
    required this.dropoffArea,
    required this.dropoffShortAddress,
    required this.codAmountPkr,
    required this.expiresAtLabel,
    required this.status,
  });

  final String offerId;
  final String orderId;
  final String orderCode;
  final String pickupLabel;
  final String dropoffArea;
  final String dropoffShortAddress;
  final int codAmountPkr;
  final String expiresAtLabel;
  final String status;
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.timeAgo,
    this.isUnread = false,
    this.type = 'SYSTEM',
    this.category = 'SYSTEM',
    this.priority = 'NORMAL',
    this.relatedOrderId,
    this.actionScreen,
    this.actionOrderCode,
  });

  final String id;
  final String title;
  final String body;
  final String timeAgo;
  final bool isUnread;
  final String type;
  final String category;
  final String priority;
  final String? relatedOrderId;
  final String? actionScreen;
  final String? actionOrderCode;
}

class DeliveryArea {
  const DeliveryArea({
    required this.id,
    required this.city,
    required this.name,
    required this.displayLabel,
    required this.centerLat,
    required this.centerLng,
    this.deliveryFeePkr = 100,
    this.freeDeliveryThresholdPkr = 1500,
    this.minOrderPkr = 0,
  });

  final String id;
  final String city;
  final String name;
  final String displayLabel;
  final double centerLat;
  final double centerLng;
  final int deliveryFeePkr;
  final int freeDeliveryThresholdPkr;
  final int minOrderPkr;
}

class CategoryRelationshipRule {
  const CategoryRelationshipRule({
    required this.id,
    required this.sourceCategoryId,
    required this.relatedCategoryId,
    required this.relatedCategoryName,
    this.displayOrder = 0,
    this.isEnabled = true,
    this.maxProductsToDisplay = 3,
    this.sectionTitleOverride,
  });

  final String id;
  final CategoryId sourceCategoryId;
  final CategoryId relatedCategoryId;
  final String relatedCategoryName;
  final int displayOrder;
  final bool isEnabled;
  final int maxProductsToDisplay;
  final String? sectionTitleOverride;
}

class LoyaltySummary {
  const LoyaltySummary({
    this.coinBalance = 0,
    this.codEligible = false,
    this.codEligibilityLabel = '',
    this.availableRewardCodes = const [],
  });

  final int coinBalance;
  final bool codEligible;
  final String codEligibilityLabel;
  final List<String> availableRewardCodes;
}

class PaymentAccount {
  const PaymentAccount({
    required this.providerId,
    required this.displayTitle,
    this.accountTitle = '',
    this.accountNumber = '',
    this.iban = '',
    this.isEnabled = true,
  });

  final String providerId;
  final String displayTitle;
  final String accountTitle;
  final String accountNumber;
  final String iban;
  final bool isEnabled;
}

class LocationPromotionDeal {
  const LocationPromotionDeal({
    required this.dealId,
    required this.title,
    required this.customerPricePkr,
    this.subtitle = '',
    this.imageUrl,
    this.badgeLabel = 'DEAL',
    this.merchantDisplayLabel = 'BFC Kitchen',
    this.productIds = const [],
  });

  final String dealId;
  final String title;
  final int customerPricePkr;
  final String subtitle;
  final String? imageUrl;
  final String badgeLabel;
  final String merchantDisplayLabel;
  final List<String> productIds;

  int get customerDealPricePkr => customerPricePkr;
  String? get coverImageUrl => imageUrl;

  bool isVisibleFor(Iterable<Product> products) {
    final visible = [
      for (final product in products)
        if (product.isAvailable) product,
    ];
    if (productIds.isNotEmpty) {
      return productIds.every(
        (id) => visible.any((product) => product.id == id),
      );
    }
    final haystack = title.toLowerCase();
    if (visible.any((product) => haystack.contains(product.name.toLowerCase()))) {
      return true;
    }
    return !haystack.contains('pizza') &&
        !haystack.contains('burger') &&
        !haystack.contains('deal');
  }
}

class MerchantDeal {
  const MerchantDeal({
    required this.id,
    required this.title,
    required this.status,
    this.customerPricePkr = 0,
    this.isPaused = false,
    this.areaId,
  });

  final String id;
  final String title;
  final String status;
  final int customerPricePkr;
  final bool isPaused;
  final String? areaId;
}

class MerchantRiderAccount {
  const MerchantRiderAccount({
    required this.id,
    required this.fullName,
    required this.phone,
    required this.email,
    required this.status,
    this.riderCode = '',
    this.areaId,
    this.areaLabel,
    this.bikeNumber = '',
    this.cnic = '',
    this.merchantName = '',
  });

  final String id;
  final String fullName;
  final String phone;
  final String email;
  final String status;
  final String riderCode;
  final String? areaId;
  final String? areaLabel;
  final String bikeNumber;
  final String cnic;
  final String merchantName;

  bool get isActive => status == 'ACTIVE';
}

class MerchantCatalogProduct {
  const MerchantCatalogProduct({
    required this.id,
    required this.title,
    required this.pricePkr,
    this.description = '',
    this.categoryId = 'PIZZA',
    this.imageUrl,
    this.isActive = true,
    this.approvalStatus = 'APPROVED',
    this.hasPendingPriceChange = false,
    this.variants = const [],
    this.optionConfig = const ProductOptionConfig(),
  });

  final String id;
  final String title;
  final String description;
  final int pricePkr;
  final String categoryId;
  final String? imageUrl;
  final bool isActive;
  final String approvalStatus;
  final bool hasPendingPriceChange;
  final List<MerchantProductVariantDraft> variants;
  final ProductOptionConfig optionConfig;
}

class MerchantProductVariantDraft {
  const MerchantProductVariantDraft({
    required this.name,
    required this.pricePkr,
    this.id,
    this.sizeMeasurement,
  });

  final String? id;
  final String name;
  final int pricePkr;
  final String? sizeMeasurement;
}

class MerchantDeliveryAreaChoice {
  const MerchantDeliveryAreaChoice({
    required this.id,
    required this.label,
    required this.selected,
    this.radiusKm,
  });

  final String id;
  final String label;
  final bool selected;
  final double? radiusKm;
}

class MerchantProductPrice {
  const MerchantProductPrice({
    required this.productId,
    required this.productName,
    this.approvedStandardPkr,
    this.approvedHalfPkr,
    this.approvedFullPkr,
    this.pendingStandardPkr,
    this.pendingHalfPkr,
    this.pendingFullPkr,
    this.approvalStatus = 'APPROVED',
    this.hasPendingPriceChange = false,
    this.isOutOfStockToday = false,
  });

  final String productId;
  final String productName;
  final int? approvedStandardPkr;
  final int? approvedHalfPkr;
  final int? approvedFullPkr;
  final int? pendingStandardPkr;
  final int? pendingHalfPkr;
  final int? pendingFullPkr;
  final String approvalStatus;
  final bool hasPendingPriceChange;
  final bool isOutOfStockToday;
}

class MerchantPayoutSummary {
  const MerchantPayoutSummary({
    required this.orderCode,
    required this.totalSupplyCostPkr,
    required this.merchantPromoSharePkr,
    required this.netMerchantPayoutPkr,
    required this.commissionStatus,
    required this.createdAtLabel,
  });

  final String orderCode;
  final int totalSupplyCostPkr;
  final int merchantPromoSharePkr;
  final int netMerchantPayoutPkr;
  final String commissionStatus;
  final String createdAtLabel;
}

class MerchantImprovementInstruction {
  const MerchantImprovementInstruction({
    required this.id,
    required this.title,
    required this.body,
    required this.status,
    this.correctiveAction = '',
  });

  final String id;
  final String title;
  final String body;
  final String status;
  final String correctiveAction;
}

class MerchantOnboardingRequest {
  const MerchantOnboardingRequest({
    required this.id,
    required this.kitchenName,
    required this.status,
  });

  final String id;
  final String kitchenName;
  final String status;
}

class OrderChatMessage {
  const OrderChatMessage({
    required this.body,
    required this.senderRole,
    required this.sentTime,
    this.isMine = false,
  });

  final String body;
  final String senderRole;
  final String sentTime;
  final bool isMine;
}

class OrderChatState {
  const OrderChatState({
    this.orderId = '',
    this.orderStatus = '',
    this.chatOpen = false,
    this.canSend = false,
    this.messages = const [],
  });

  final String orderId;
  final String orderStatus;
  final bool chatOpen;
  final bool canSend;
  final List<OrderChatMessage> messages;
}

enum AdminSection {
  overview,
  merchants,
  merchantApprovals,
  products,
  priceApprovals,
  dealApprovals,
  platformPricing,
  merchantCharges,
  paymentManagement,
  deliveryPricing,
  orders,
  riders,
  customers,
  finance,
  codReconciliation,
  settlements,
  expenses,
  chats,
  customerReviews,
  deliveryAreas,
  offers,
  reports,
  auditLogs,
  settings,
  orderAlarms,
}

extension AdminSectionX on AdminSection {
  String get title {
    switch (this) {
      case AdminSection.overview:
        return 'Overview';
      case AdminSection.merchants:
        return 'Merchants';
      case AdminSection.merchantApprovals:
        return 'Merchant Approvals';
      case AdminSection.products:
        return 'Products';
      case AdminSection.priceApprovals:
        return 'Price Approvals';
      case AdminSection.dealApprovals:
        return 'Deal Approvals';
      case AdminSection.platformPricing:
        return 'Platform Defaults';
      case AdminSection.merchantCharges:
        return 'Merchant Charges';
      case AdminSection.paymentManagement:
        return 'Payment Accounts';
      case AdminSection.deliveryPricing:
        return 'Delivery Pricing';
      case AdminSection.orders:
        return 'Orders';
      case AdminSection.riders:
        return 'Riders';
      case AdminSection.customers:
        return 'Customers';
      case AdminSection.finance:
        return 'Finance';
      case AdminSection.codReconciliation:
        return 'COD Reconciliation';
      case AdminSection.settlements:
        return 'Settlements';
      case AdminSection.expenses:
        return 'Expenses';
      case AdminSection.chats:
        return 'Chats & Support';
      case AdminSection.customerReviews:
        return 'Customer Reviews';
      case AdminSection.deliveryAreas:
        return 'Delivery Areas';
      case AdminSection.offers:
        return 'Offers & Promos';
      case AdminSection.reports:
        return 'Reports';
      case AdminSection.auditLogs:
        return 'Audit Logs';
      case AdminSection.settings:
        return 'Settings';
      case AdminSection.orderAlarms:
        return 'Order Alarms';
    }
  }

  String get group {
    switch (this) {
      case AdminSection.overview:
        return 'Command Center';
      case AdminSection.merchants:
      case AdminSection.merchantApprovals:
      case AdminSection.orders:
      case AdminSection.riders:
      case AdminSection.customers:
        return 'Operations';
      case AdminSection.products:
      case AdminSection.priceApprovals:
      case AdminSection.dealApprovals:
      case AdminSection.deliveryAreas:
      case AdminSection.offers:
        return 'Catalog & Network';
      case AdminSection.platformPricing:
      case AdminSection.merchantCharges:
      case AdminSection.paymentManagement:
      case AdminSection.deliveryPricing:
      case AdminSection.finance:
      case AdminSection.codReconciliation:
      case AdminSection.settlements:
      case AdminSection.expenses:
        return 'Finance';
      case AdminSection.chats:
      case AdminSection.customerReviews:
        return 'Communication';
      case AdminSection.reports:
      case AdminSection.auditLogs:
      case AdminSection.settings:
      case AdminSection.orderAlarms:
        return 'Governance';
    }
  }

  String get subtitle {
    switch (this) {
      case AdminSection.overview:
        return 'Live marketplace KPIs, pending actions, and recent activity';
      case AdminSection.merchants:
        return 'Create, edit, suspend, and review kitchen operations';
      case AdminSection.merchantApprovals:
        return 'Review pending merchant onboarding applications';
      case AdminSection.products:
        return 'Catalog, categories, gallery, and area price overrides';
      case AdminSection.priceApprovals:
        return 'Approve or reject merchant supply-price submissions';
      case AdminSection.dealApprovals:
        return 'Review merchant deals, schedules, stock, and promotions';
      case AdminSection.platformPricing:
        return 'Platform-wide markup and pricing defaults';
      case AdminSection.merchantCharges:
        return 'Merchant-specific platform charge percentages';
      case AdminSection.paymentManagement:
        return 'Receiving accounts and prepaid payment verification';
      case AdminSection.deliveryPricing:
        return 'Free radius, per-kilometre rates, and pricing history';
      case AdminSection.orders:
        return 'Search, dispatch, reassign riders, and update order status';
      case AdminSection.riders:
        return 'Create riders, assign kitchens, and manage availability';
      case AdminSection.customers:
        return 'Customer accounts, loyalty, COD eligibility, and status';
      case AdminSection.finance:
        return 'GMV, BFC contribution, delivery margin, and settlements';
      case AdminSection.codReconciliation:
        return 'Rider COD collections and reconciliation';
      case AdminSection.settlements:
        return 'Merchant payable batches, payouts, and reversals';
      case AdminSection.expenses:
        return 'Operational expenses and reporting history';
      case AdminSection.chats:
        return 'Support threads, replies, and complaint handling';
      case AdminSection.customerReviews:
        return 'Private customer feedback and merchant instructions';
      case AdminSection.deliveryAreas:
        return 'Delivery area coverage, fees, and availability';
      case AdminSection.offers:
        return 'Platform offers, validity, and funding rules';
      case AdminSection.reports:
        return 'Sales, order, merchant, payment, and finance reports';
      case AdminSection.auditLogs:
        return 'Administrative activity, actors, and entity references';
      case AdminSection.settings:
        return 'Application settings and support contact configuration';
      case AdminSection.orderAlarms:
        return 'Kitchen bell tones, ring duration, and merchant alarm tokens';
    }
  }

  String get queryValue => name;

  static AdminSection parse(String? raw) {
    for (final section in AdminSection.values) {
      if (section.name == raw) return section;
    }
    return AdminSection.overview;
  }
}
