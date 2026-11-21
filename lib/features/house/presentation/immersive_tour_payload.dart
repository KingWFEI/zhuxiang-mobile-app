import '../../../core/network/image_url_resolver.dart';
import '../data/models/immersive_tour.dart';

/// Data passed to the locally bundled WebView viewer.
Map<String, dynamic> buildImmersiveTourPayload(ImmersiveTour tour) {
  return _resolveImageUrls(tour.toJson());
}

const _imageUrlKeys = {
  'imageUrl',
  'thumbnailUrl',
  'coverImageUrl',
  'floorPlanUrl',
  'targetImageUrl',
};

Map<String, dynamic> _resolveImageUrls(Map<String, dynamic> json) {
  return json.map((key, value) {
    if (_imageUrlKeys.contains(key) && value is String) {
      return MapEntry(key, resolveImageUrl(value));
    }
    if (value is Map<String, dynamic>) {
      return MapEntry(key, _resolveImageUrls(value));
    }
    if (value is List) {
      return MapEntry(
        key,
        value.map((item) {
          return item is Map<String, dynamic> ? _resolveImageUrls(item) : item;
        }).toList(),
      );
    }
    return MapEntry(key, value);
  });
}
