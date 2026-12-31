import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/sync_service.dart';

Project _project({String? accessLost}) => Project(
    id: 'p1',
    name: 'Blok A',
    description: '',
    geometryType: GeometryType.point,
    formFields: const [],
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    accessLost: accessLost);

void main() {
  final result = BatchSyncResult(
      total: 3, successCount: 0, failCount: 3, errors: const [], failedIds: const ['a', 'b', 'c']);

  test('yang menunggu keputusan user tidak dikirim ulang', () {
    expect(result.retryableIds(_project(), {'b'}), {'a', 'c'});
    expect(result.retryableIds(_project(), {'a', 'b', 'c'}), isEmpty);
  });

  test('akses project hilang: tidak ada yang bisa dikirim ulang', () {
    expect(result.retryableIds(_project(accessLost: 'not_member'), {}), isEmpty);
  });
}
