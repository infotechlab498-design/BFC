import '../../domain/models/bfc_models.dart';

const protectedRoleRoutes = {
  '/admin',
  '/merchant',
  '/merchant/availability',
  '/merchant/deals/new',
  '/merchant/areas',
  '/merchant/orders',
  '/rider',
  '/rider/unlock',
  '/checkout',
  '/notifications',
};

/// Full browser location captured before splash so refresh can restore
/// `/admin?section=...` after the role check.
String? pendingAuthLocation;

/// Keep only the in-app path and query so splash can restore `/admin?section=`.
String? adminPathFromPending(String? pending) {
  if (pending == null || pending.isEmpty) return null;
  final uri = Uri.tryParse(pending);
  if (uri == null) return null;
  final path = uri.path.isEmpty ? pending : uri.path;
  if (!path.startsWith('/admin')) return null;
  if (uri.hasQuery) return '$path?${uri.query}';
  return path;
}

String homeForRole(UserRole? role) {
  switch (role) {
    case UserRole.merchant:
      return '/merchant';
    case UserRole.rider:
      return '/rider';
    case UserRole.superAdmin:
      return '/admin';
    case UserRole.customer:
    case null:
      return '/home';
  }
}

bool isProtectedRoleRoute(String location) {
  if (protectedRoleRoutes.contains(location)) return true;
  return location.startsWith('/merchant/orders/');
}

/// Customers and signed-out visitors must share a live GPS fix before browsing.
bool customerLocationRequired({
  required UserRole? role,
  required bool signedIn,
}) {
  if (!signedIn) return true;
  return role == UserRole.customer;
}

bool _locationExempt(String location) {
  return location == '/splash' ||
      location == '/login' ||
      location == '/signup' ||
      location == '/merchant/register' ||
      location == '/location';
}

/// Role comes from the restored database profile, never from the browser URL.
String? resolveAuthRedirect({
  required bool splashDone,
  required UserRole? role,
  required bool signedIn,
  required String location,
  bool sessionReady = true,
  bool riderAccessUnlocked = true,
  bool locationReady = true,
}) {
  if (!splashDone || !sessionReady) {
    if (location == '/login' || location == '/signup') {
      return null;
    }
    return location == '/splash' ? null : '/splash';
  }
  final needsLocation =
      customerLocationRequired(role: role, signedIn: signedIn) &&
      !locationReady;

  if (location == '/splash') {
    if (role == UserRole.rider && signedIn && !riderAccessUnlocked) {
      return '/rider/unlock';
    }
    if (needsLocation) return '/location';
    return homeForRole(role);
  }

  if (needsLocation && !_locationExempt(location)) {
    return '/location';
  }
  if (location == '/location' && !needsLocation) {
    return homeForRole(role);
  }

  if (!signedIn && isProtectedRoleRoute(location)) {
    return '/login';
  }

  if (role == UserRole.merchant &&
      location != '/merchant' &&
      location != '/merchant/availability' &&
      location != '/merchant/deals/new' &&
      location != '/merchant/areas' &&
      !location.startsWith('/merchant/orders/') &&
      location != '/notifications') {
    return '/merchant';
  }
  if (role == UserRole.rider) {
    if (!riderAccessUnlocked) {
      return location == '/rider/unlock' ? null : '/rider/unlock';
    }
    if (location == '/rider/unlock') return '/rider';
    if (location != '/rider' && location != '/notifications') {
      return '/rider';
    }
  }
  if (role == UserRole.superAdmin &&
      location != '/admin' &&
      location != '/notifications') {
    return '/admin';
  }

  if (location == '/admin' && role != UserRole.superAdmin) {
    return signedIn ? homeForRole(role) : '/login';
  }
  if ((location == '/merchant' ||
          location == '/merchant/availability' ||
          location == '/merchant/deals/new' ||
          location == '/merchant/areas' ||
          location.startsWith('/merchant/orders/')) &&
      role != UserRole.merchant) {
    return signedIn ? homeForRole(role) : '/login';
  }
  if ((location == '/rider' || location == '/rider/unlock') &&
      role != UserRole.rider) {
    return signedIn ? homeForRole(role) : '/login';
  }
  return null;
}
