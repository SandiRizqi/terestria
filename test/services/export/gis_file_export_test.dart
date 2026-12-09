import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/export/gis_file_export.dart';
import 'package:geoform_app/services/layer_import/shapefile_reader.dart';
import 'package:xml/xml.dart';

// Ekspor project ke KML dan Shapefile (ZIP), selain GeoJSON & CSV.

final _t = DateTime.utc(2026, 9, 29, 3);

GeoPoint _p(double lon, double lat) =>
    GeoPoint(latitude: lat, longitude: lon, timestamp: _t);

Project _project(GeometryType type, {List<FormFieldModel> fields = const []}) => Project(
      id: 'p1',
      name: 'Blok A & B',
      description: '',
      geometryType: type,
      formFields: fields,
      createdAt: _t,
      updatedAt: _t,
    );

GeoData _data(String id, List<GeoPoint> points, {Map<String, dynamic> form = const {}}) =>
    GeoData(
      id: id,
      projectId: 'p1',
      formData: form,
      points: points,
      createdAt: _t,
      updatedAt: _t,
      collectedBy: 'surveyor',
    );

final _fields = [
  FormFieldModel(id: 'a', label: 'Nama Jalan', type: FieldType.text),
  FormFieldModel(id: 'b', label: 'Foto', type: FieldType.photo),
];

Map<String, ArchiveFile> _unzip(List<int> bytes) => {
      for (final f in ZipDecoder().decodeBytes(bytes)) f.name: f,
    };

Uint8List _bytes(ArchiveFile f) => Uint8List.fromList(f.content as List<int>);

/// Baca shapefile di ZIP dengan pembaca impor layer app sendiri.
Map<String, dynamic> _readBack(Map<String, ArchiveFile> files, String base) => shapefileToGeoJson(
      shp: _bytes(files['$base.shp']!),
      dbf: _bytes(files['$base.dbf']!),
      cpg: utf8.decode(_bytes(files['$base.cpg']!)),
    );

void main() {
  group('KML', () {
    test('one placemark per valid record, attributes in ExtendedData, special characters escaped',
        () {
      final export = projectKml(_project(GeometryType.line, fields: _fields), [
        _data('l1', [_p(106.8, -6.2), _p(106.81, -6.21)],
            form: {'Nama Jalan': 'Jl. <Merdeka> & "Raya"', 'Foto': [{'localPath': '/a.jpg'}]}),
        _data('short', [_p(1, 1)]),
      ]);

      expect(export.featureCount, 1);
      expect(export.skippedIds, ['short']);
      final doc = XmlDocument.parse(utf8.decode(export.bytes));
      expect(doc.findAllElements('Document').single.getElement('name')!.innerText, 'Blok A & B');
      final placemark = doc.findAllElements('Placemark').single;
      expect(placemark.findAllElements('coordinates').single.innerText.trim(),
          '106.8,-6.2 106.81,-6.21');
      final data = {
        for (final d in placemark.findAllElements('Data'))
          d.getAttribute('name'): d.getElement('value')!.innerText,
      };
      expect(data['Nama Jalan'], 'Jl. <Merdeka> & "Raya"');
      expect(data['id'], 'l1');
      expect(data['Foto'], '1', reason: 'photo fields export their photo count');
    });

    test('polygons are closed rings in an outer boundary', () {
      final export = projectKml(_project(GeometryType.polygon), [
        _data('g1', [_p(0, 0), _p(0, 1), _p(1, 1), _p(1, 0)]),
      ]);
      final doc = XmlDocument.parse(utf8.decode(export.bytes));
      final ring = doc
          .findAllElements('outerBoundaryIs')
          .single
          .findAllElements('coordinates')
          .single
          .innerText
          .trim()
          .split(' ');
      expect(ring, hasLength(5));
      expect(ring.first, ring.last);
    });
  });

  group('Shapefile', () {
    test('points round-trip through the app shapefile reader, with UTF-8 attributes', () {
      final export = projectShapefileZip(_project(GeometryType.point, fields: _fields), [
        _data('a', [_p(106.8, -6.2)], form: {'Nama Jalan': 'Jalan Ütara – 東', 'Foto': []}),
        _data('b', [_p(107.5, -6.9)], form: {'Nama Jalan': 'Kedua'}),
        _data('none', const []),
      ]);

      expect(export.featureCount, 2);
      expect(export.skippedIds, ['none']);
      final files = _unzip(export.bytes);
      expect(files.keys, containsAll(['Blok_A_B.shp', 'Blok_A_B.shx', 'Blok_A_B.dbf',
          'Blok_A_B.prj', 'Blok_A_B.cpg', 'columns.txt']));
      expect(utf8.decode(_bytes(files['Blok_A_B.prj']!)), contains('WGS_1984'));

      final features = _readBack(files, 'Blok_A_B')['features'] as List;
      expect(features, hasLength(2));
      expect(features[0]['geometry'], {'type': 'Point', 'coordinates': [106.8, -6.2]});
      expect(features[1]['geometry']['coordinates'], [107.5, -6.9]);
      expect(features[0]['properties']['Nama_Jalan'], 'Jalan Ütara – 東');
      expect(features[0]['properties']['id'], 'a');
      expect(features[0]['properties']['Foto'], 0);
      expect(features[0]['properties']['pointCount'], 1);
    });

    test('lines and polygons keep their coordinates', () {
      final line = projectShapefileZip(_project(GeometryType.line), [
        _data('l', [_p(1, 1), _p(2, 2), _p(3, 1)]),
      ]);
      final lineBack = _readBack(_unzip(line.bytes), 'Blok_A_B')['features'] as List;
      expect(lineBack.single['geometry'], {
        'type': 'LineString',
        'coordinates': [[1.0, 1.0], [2.0, 2.0], [3.0, 1.0]],
      });

      final square = [_p(0, 0), _p(1, 0), _p(1, 1), _p(0, 1)];
      final polygon = projectShapefileZip(_project(GeometryType.polygon), [_data('g', square)]);
      final polyBack = _readBack(_unzip(polygon.bytes), 'Blok_A_B')['features'] as List;
      final geometry = polyBack.single['geometry'] as Map;
      expect(geometry['type'], 'Polygon', reason: 'outer ring must be clockwise');
      final ring = (geometry['coordinates'] as List).single as List;
      expect(ring, hasLength(5));
      expect(ring.first, ring.last);
      expect({for (final c in ring) '${c[0]},${c[1]}'}, {'0.0,0.0', '1.0,0.0', '1.0,1.0', '0.0,1.0'});
    });

    test('the .shx index points at every .shp record and file lengths match', () {
      final export = projectShapefileZip(_project(GeometryType.line), [
        _data('l1', [_p(1, 1), _p(2, 2)]),
        _data('l2', [_p(3, 3), _p(4, 4), _p(5, 5)]),
      ]);
      final files = _unzip(export.bytes);
      final shp = ByteData.sublistView(_bytes(files['Blok_A_B.shp']!));
      final shx = ByteData.sublistView(_bytes(files['Blok_A_B.shx']!));
      expect(shp.getInt32(24, Endian.big) * 2, shp.lengthInBytes);
      expect(shx.getInt32(24, Endian.big) * 2, shx.lengthInBytes);
      expect(shx.lengthInBytes, 100 + 2 * 8);
      for (var i = 0; i < 2; i++) {
        final offset = shx.getInt32(100 + i * 8, Endian.big) * 2;
        final length = shx.getInt32(104 + i * 8, Endian.big);
        expect(shp.getInt32(offset, Endian.big), i + 1, reason: 'record number');
        expect(shp.getInt32(offset + 4, Endian.big), length);
      }
    });

    test('long and clashing labels become unique 10-character columns, listed in columns.txt', () {
      final fields = [
        FormFieldModel(id: 'a', label: 'Keterangan Lokasi Pertama', type: FieldType.text),
        FormFieldModel(id: 'b', label: 'Keterangan Lokasi Kedua', type: FieldType.text),
        FormFieldModel(id: 'c', label: 'id', type: FieldType.text),
      ];
      final export = projectShapefileZip(_project(GeometryType.point, fields: fields), [
        _data('a', [_p(1, 1)], form: {
          'Keterangan Lokasi Pertama': 'satu',
          'Keterangan Lokasi Kedua': 'dua',
          'id': 'form id',
        }),
      ]);
      final files = _unzip(export.bytes);
      final props = (_readBack(files, 'Blok_A_B')['features'] as List).single['properties'] as Map;
      expect(props.keys.every((k) => (k as String).length <= 10), isTrue);
      expect(props.keys.toSet(), hasLength(props.length));
      expect(props.values, containsAll(['satu', 'dua', 'form id', 'a']));
      final columns = utf8.decode(_bytes(files['columns.txt']!));
      expect(columns, contains('Keterangan Lokasi Pertama'));
      expect(columns, contains('Keterangan Lokasi Kedua'));
    });

    test('text longer than a DBF column is cut without breaking UTF-8', () {
      final long = 'é' * 200; // 400 byte
      final export = projectShapefileZip(
          _project(GeometryType.point, fields: [FormFieldModel(id: 'a', label: 'Catatan', type: FieldType.text)]),
          [_data('a', [_p(1, 1)], form: {'Catatan': long})]);
      final props =
          (_readBack(_unzip(export.bytes), 'Blok_A_B')['features'] as List).single['properties'] as Map;
      final cut = props['Catatan'] as String;
      expect(utf8.encode(cut).length, lessThanOrEqualTo(254));
      expect(long.startsWith(cut), isTrue);
      expect(cut, isNot(contains('�')));
    });
  });
}
