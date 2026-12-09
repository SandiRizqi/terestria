import 'package:geoform_app/models/geo_data_model.dart';

/// Titik uji di sekitar Bogor; [i] menggeser posisinya sedikit.
GeoPoint testPoint(int i, {double lat = -6.6, double lng = 106.8}) => GeoPoint(
      latitude: lat + i * 0.0001,
      longitude: lng + i * 0.0001,
      accuracy: 3.5,
      timestamp: DateTime.utc(2026, 11, 18, 8).add(Duration(seconds: i)),
    );

GeoData testRecord(
  String id, {
  String projectId = 'p1',
  int points = 1,
  bool isSynced = false,
  DateTime? updatedAt,
  Map<String, dynamic>? formData,
}) =>
    GeoData(
      id: id,
      projectId: projectId,
      formData: formData ?? {'Nama': 'Titik $id'},
      points: [for (var i = 0; i < points; i++) testPoint(i)],
      createdAt: DateTime.utc(2026, 11, 18, 8),
      updatedAt: updatedAt ?? DateTime.utc(2026, 11, 18, 9),
      isSynced: isSynced,
      collectedBy: 'budi',
    );
