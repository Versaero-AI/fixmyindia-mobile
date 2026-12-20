import 'package:latlong2/latlong.dart';

/// Returns a map point only when a report has a real, valid GPS coordinate.
/// Missing, non-finite, out-of-range and default 0,0 coordinates are excluded.
LatLng? reportMapPoint(Map<String, dynamic> report) {
  final latitude = report['lat'];
  final longitude = report['lng'];
  if (latitude is! num || longitude is! num) return null;

  final lat = latitude.toDouble();
  final lng = longitude.toDouble();
  if (!lat.isFinite || !lng.isFinite) return null;
  if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
  if (lat == 0 && lng == 0) return null;

  return LatLng(lat, lng);
}
