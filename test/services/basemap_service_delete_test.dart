import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/basemap_model.dart';
import 'package:geoform_app/services/basemap_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late List<String> cleaned;
  late BasemapService service;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    cleaned = [];
    service = BasemapService(deletePdfData: (id) async => cleaned.add(id));
    await service.saveBasemap(Basemap(
        id: 'pdf1', name: 'PDF', type: BasemapType.pdf, urlTemplate: 'overlay://pdf1'));
    await service.saveBasemap(Basemap(
        id: 'tms1', name: 'TMS', type: BasemapType.custom, urlTemplate: 'https://t/{z}/{x}/{y}.png'));
  });

  test('deleting a PDF basemap also removes its files and tile cache', () async {
    await service.deleteBasemap('pdf1');
    expect(cleaned, ['pdf1']);
    expect((await service.getBasemaps()).map((b) => b.id), isNot(contains('pdf1')));
  });

  test('deleting a TMS basemap leaves PDF data alone', () async {
    await service.deleteBasemap('tms1');
    expect(cleaned, isEmpty);
  });

  test('a cleanup failure does not stop the basemap from being deleted', () async {
    final failing = BasemapService(deletePdfData: (_) async => throw Exception('disk'));
    await failing.deleteBasemap('pdf1');
    expect((await failing.getBasemaps()).map((b) => b.id), isNot(contains('pdf1')));
  });
}
