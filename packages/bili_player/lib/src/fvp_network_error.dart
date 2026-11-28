/// MDK exposes reader failures as negative event values. The category spelling
/// changes between SDK releases (`reader.*`, `avio.*`, `http.*`), so classify
/// at this boundary instead of matching one exact event. Progress events such
/// as `reader.buffering` are non-negative and must never become failures.
bool isFvpNetworkReadError({
  required int error,
  required String category,
  required String detail,
}) {
  if (error >= 0) return false;
  final normalizedCategory = category.toLowerCase();
  final normalizedDetail = detail.toLowerCase();
  return normalizedCategory.startsWith('reader') ||
      normalizedCategory.startsWith('avio') ||
      normalizedCategory.startsWith('http') ||
      normalizedDetail.contains('network') ||
      normalizedDetail.contains('connection') ||
      normalizedDetail.contains('timed out') ||
      normalizedDetail.contains('timeout');
}
