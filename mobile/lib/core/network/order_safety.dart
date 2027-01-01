/// Timeout-after-success must be reconciled with the same checkout key.
/// A second local or fallback order must never be invented.
bool isAmbiguousOrderFailure(Object error) {
  final text = '$error'.toLowerCase();
  return text.contains('timeoutexception') ||
      text.contains('timed out') ||
      text.contains('timeout') ||
      text.contains('deadline exceeded');
}
