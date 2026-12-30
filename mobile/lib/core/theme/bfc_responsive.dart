class BfcResponsive {
  const BfcResponsive({
    required this.width,
    required this.productGridColumns,
    required this.categoryGridColumns,
    required this.horizontalPadding,
    required this.gridSpacing,
    required this.useNavigationRail,
    required this.isCompactWidth,
    required this.isTabletOrLarger,
    this.contentMaxWidth,
  });

  final double width;
  final int productGridColumns;
  final int categoryGridColumns;
  final double horizontalPadding;
  final double gridSpacing;
  final bool useNavigationRail;
  final bool isCompactWidth;
  final bool isTabletOrLarger;
  final double? contentMaxWidth;

  factory BfcResponsive.of(double width) {
    if (width < 360) {
      return BfcResponsive(
        width: width,
        productGridColumns: 2,
        categoryGridColumns: 3,
        horizontalPadding: 10,
        gridSpacing: 8,
        useNavigationRail: false,
        isCompactWidth: true,
        isTabletOrLarger: false,
      );
    }
    if (width < 400) {
      return BfcResponsive(
        width: width,
        productGridColumns: 2,
        categoryGridColumns: 4,
        horizontalPadding: 12,
        gridSpacing: 10,
        useNavigationRail: false,
        isCompactWidth: false,
        isTabletOrLarger: false,
      );
    }
    if (width < 600) {
      return BfcResponsive(
        width: width,
        productGridColumns: width >= 460 ? 3 : 2,
        categoryGridColumns: 4,
        horizontalPadding: 14,
        gridSpacing: 10,
        useNavigationRail: false,
        isCompactWidth: false,
        isTabletOrLarger: false,
      );
    }
    if (width < 900) {
      return BfcResponsive(
        width: width,
        productGridColumns: 3,
        categoryGridColumns: 4,
        horizontalPadding: 24,
        gridSpacing: 16,
        useNavigationRail: true,
        isCompactWidth: false,
        isTabletOrLarger: true,
        contentMaxWidth: 860,
      );
    }
    return BfcResponsive(
      width: width,
      productGridColumns: 4,
      categoryGridColumns: 4,
      horizontalPadding: 28,
      gridSpacing: 16,
      useNavigationRail: true,
      isCompactWidth: false,
      isTabletOrLarger: true,
      contentMaxWidth: 1120,
    );
  }
}
