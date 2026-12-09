import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../../models/form_field_model.dart';
import '../../models/geo_data_model.dart';
import '../../models/project_model.dart';
import 'geo_export.dart';

/// Hasil ekspor berkas GIS: isi berkas, jumlah fitur, dan id record yang
/// dilewati karena geometrinya tidak valid (aturan sama dengan GeoJSON, lihat
/// [GeoExport.geometryFor]).
class GisFileExport {
  final List<int> bytes;
  final int featureCount;
  final List<String> skippedIds;

  const GisFileExport(this.bytes,
      {required this.featureCount, required this.skippedIds});
}

/// Satu atribut record untuk KML / DBF. [count] = kolom angka (jumlah titik,
/// jumlah foto); selain itu teks.
typedef _Attribute = ({String label, Object? value, bool count});

/// Atribut record, urut: metadata lalu field form. Field foto diekspor sebagai
/// jumlah fotonya (path lokal tak berguna di luar HP), seperti CSV.
List<_Attribute> _attributes(Project project, GeoData d) => [
      (label: 'id', value: d.id, count: false),
      (
        label: 'createdAt',
        value: d.createdAt.toUtc().toIso8601String(),
        count: false
      ),
      (label: 'collectedBy', value: d.collectedBy ?? '', count: false),
      (label: 'pointCount', value: d.points.length, count: true),
      for (final f in project.formFields)
        if (f.type == FieldType.photo)
          (label: f.label, value: _photoCount(d.formData[f.label]), count: true)
        else
          (label: f.label, value: _text(d.formData[f.label]), count: false),
    ];

int _photoCount(Object? value) {
  if (value is List) return value.length;
  return value != null && value.toString().isNotEmpty ? 1 : 0;
}

String _text(Object? value) {
  if (value == null) return '';
  if (value is List) return value.map(_text).join('; ');
  if (value is Map) return jsonEncode(GeoExport.jsonSafe(value));
  if (value is double && !value.isFinite) return '';
  return value.toString();
}

/// Nama berkas aman dari nama project (huruf, angka, `_`).
String exportBaseName(Project project) {
  final name = project.name
      .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return name.isEmpty ? 'export' : name;
}

// ==================== KML ====================

/// KML 2.2: satu Placemark per record dengan geometri valid; atribut di
/// `ExtendedData`. Koordinat WGS84 `lon,lat[,alt]`.
GisFileExport projectKml(Project project, List<GeoData> records) {
  final skipped = <String>[];
  var count = 0;
  final b = XmlBuilder()..processing('xml', 'version="1.0" encoding="UTF-8"');
  b.element('kml', namespaces: {'http://www.opengis.net/kml/2.2': null},
      nest: () {
    b.element('Document', nest: () {
      b.element('name', nest: project.name);
      for (final d in records) {
        final geometry = GeoExport.geometryFor(project.geometryType, d.points);
        if (geometry == null) {
          skipped.add(d.id);
          continue;
        }
        count++;
        final attributes = _attributes(project, d);
        final title = attributes
            .skip(4)
            .where((a) => !a.count && (a.value as String).trim().isNotEmpty)
            .map((a) => a.value as String)
            .firstOrNull;
        b.element('Placemark', nest: () {
          b.element('name', nest: title ?? d.id);
          b.element('ExtendedData', nest: () {
            for (final a in attributes) {
              b.element('Data', attributes: {'name': a.label}, nest: () {
                b.element('value', nest: a.value.toString());
              });
            }
          });
          _kmlGeometry(b, geometry);
        });
      }
    });
  });
  return GisFileExport(
      utf8.encode(b.buildDocument().toXmlString(pretty: true)),
      featureCount: count,
      skippedIds: skipped);
}

String _kmlCoordinates(List positions) =>
    positions.map((p) => (p as List).join(',')).join(' ');

void _kmlGeometry(XmlBuilder b, Map<String, dynamic> geometry) {
  final coords = geometry['coordinates'] as List;
  switch (geometry['type']) {
    case 'Point':
      b.element('Point', nest: () {
        b.element('coordinates', nest: coords.join(','));
      });
    case 'LineString':
      b.element('LineString', nest: () {
        b.element('coordinates', nest: _kmlCoordinates(coords));
      });
    case 'Polygon':
      b.element('Polygon', nest: () {
        b.element('outerBoundaryIs', nest: () {
          b.element('LinearRing', nest: () {
            b.element('coordinates', nest: _kmlCoordinates(coords.first as List));
          });
        });
      });
  }
}

// ==================== SHAPEFILE ====================

const _prjWgs84 = 'GEOGCS["GCS_WGS_1984",DATUM["D_WGS_1984",'
    'SPHEROID["WGS_1984",6378137.0,298.257223563]],PRIMEM["Greenwich",0.0],'
    'UNIT["Degree",0.0174532925199433]]';

/// Panjang maksimal kolom teks DBF (byte).
const _maxText = 254;

/// Shapefile ESRI dalam ZIP: `.shp`, `.shx`, `.dbf` (UTF-8, `.cpg`), `.prj`
/// WGS84, dan `columns.txt` (nama kolom DBF ↔ label field, karena nama kolom
/// DBF maksimal 10 karakter). Tipe mengikuti project: Point, PolyLine, atau
/// Polygon (XY saja).
GisFileExport projectShapefileZip(Project project, List<GeoData> records) {
  final skipped = <String>[];
  final shapes = <List<List<List<double>>>>[]; // per record: part → titik [x, y]
  final rows = <List<_Attribute>>[];
  for (final d in records) {
    final geometry = GeoExport.geometryFor(project.geometryType, d.points);
    if (geometry == null) {
      skipped.add(d.id);
      continue;
    }
    List<double> xy(Object p) => [
          ((p as List)[0] as num).toDouble(),
          (p[1] as num).toDouble(),
        ];
    final coords = geometry['coordinates'] as List;
    shapes.add(switch (geometry['type']) {
      'Point' => [
          [xy(coords)]
        ],
      'LineString' => [
          [for (final p in coords) xy(p)]
        ],
      // GeoJSON: ring luar berlawanan jarum jam; shapefile: searah jarum jam.
      _ => [
          [for (final p in (coords.first as List).reversed) xy(p)]
        ],
    });
    rows.add(_attributes(project, d));
  }

  final shapeType = switch (project.geometryType) {
    GeometryType.point => 1,
    GeometryType.line => 3,
    GeometryType.polygon => 5,
  };
  final (shp, shx) = _shpAndShx(shapeType, shapes);
  final labels = _attributes(project, _blank).map((a) => a.label).toList();
  final counts = _attributes(project, _blank).map((a) => a.count).toList();
  final names = dbfColumnNames(labels);
  final dbf = _dbf(names, counts, rows);

  final base = exportBaseName(project);
  final columns = StringBuffer('DBF column\tField\n');
  for (var i = 0; i < names.length; i++) {
    columns.writeln('${names[i]}\t${labels[i]}');
  }
  final archive = Archive();
  void add(String name, List<int> bytes) =>
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
  add('$base.shp', shp);
  add('$base.shx', shx);
  add('$base.dbf', dbf);
  add('$base.prj', utf8.encode(_prjWgs84));
  add('$base.cpg', utf8.encode('UTF-8'));
  add('columns.txt', utf8.encode(columns.toString()));
  return GisFileExport(ZipEncoder().encode(archive),
      featureCount: shapes.length, skippedIds: skipped);
}

final _blank = GeoData(
  id: '',
  projectId: '',
  formData: const {},
  points: const [],
  createdAt: DateTime.utc(1970),
  updatedAt: DateTime.utc(1970),
);

/// Nama kolom DBF untuk [labels]: ASCII `[A-Za-z0-9_]`, maksimal 10 karakter,
/// unik (yang bentrok diberi akhiran `_2`, `_3`, …).
List<String> dbfColumnNames(List<String> labels) {
  final used = <String>{};
  final out = <String>[];
  for (final label in labels) {
    var name = label
        .replaceAll(RegExp(r'[^A-Za-z0-9_]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (name.isEmpty) name = 'field';
    if (RegExp(r'^[0-9]').hasMatch(name)) name = 'F$name';
    var candidate = name.length > 10 ? name.substring(0, 10) : name;
    for (var n = 2; used.contains(candidate.toLowerCase()); n++) {
      final suffix = '_$n';
      final head = name.length > 10 - suffix.length
          ? name.substring(0, 10 - suffix.length)
          : name;
      candidate = '$head$suffix';
    }
    used.add(candidate.toLowerCase());
    out.add(candidate);
  }
  return out;
}

/// Isi `.shp` dan `.shx` untuk [shapes] bertipe [shapeType].
(List<int>, List<int>) _shpAndShx(
    int shapeType, List<List<List<List<double>>>> shapes) {
  final contents = <Uint8List>[];
  for (final parts in shapes) {
    final points = parts.expand((p) => p).toList();
    if (shapeType == 1) {
      final c = ByteData(20)
        ..setInt32(0, 1, Endian.little)
        ..setFloat64(4, points.first[0], Endian.little)
        ..setFloat64(12, points.first[1], Endian.little);
      contents.add(c.buffer.asUint8List());
      continue;
    }
    final size = 44 + 4 * parts.length + 16 * points.length;
    final c = ByteData(size)..setInt32(0, shapeType, Endian.little);
    _writeBox(c, 4, points);
    c
      ..setInt32(36, parts.length, Endian.little)
      ..setInt32(40, points.length, Endian.little);
    var start = 0;
    for (var i = 0; i < parts.length; i++) {
      c.setInt32(44 + 4 * i, start, Endian.little);
      start += parts[i].length;
    }
    var pos = 44 + 4 * parts.length;
    for (final p in points) {
      c
        ..setFloat64(pos, p[0], Endian.little)
        ..setFloat64(pos + 8, p[1], Endian.little);
      pos += 16;
    }
    contents.add(c.buffer.asUint8List());
  }

  final all = [for (final parts in shapes) ...parts.expand((p) => p)];
  final shpLength = 100 + contents.fold<int>(0, (n, c) => n + 8 + c.length);
  final shxLength = 100 + 8 * contents.length;
  final shp = BytesBuilder(copy: false)..add(_header(shapeType, shpLength, all));
  final shx = BytesBuilder(copy: false)..add(_header(shapeType, shxLength, all));
  var offset = 100;
  for (var i = 0; i < contents.length; i++) {
    final words = contents[i].length ~/ 2;
    final rec = ByteData(8)
      ..setInt32(0, i + 1, Endian.big)
      ..setInt32(4, words, Endian.big);
    shp
      ..add(rec.buffer.asUint8List())
      ..add(contents[i]);
    final index = ByteData(8)
      ..setInt32(0, offset ~/ 2, Endian.big)
      ..setInt32(4, words, Endian.big);
    shx.add(index.buffer.asUint8List());
    offset += 8 + contents[i].length;
  }
  return (shp.takeBytes(), shx.takeBytes());
}

void _writeBox(ByteData d, int at, List<List<double>> points) {
  var (minX, minY, maxX, maxY) = (0.0, 0.0, 0.0, 0.0);
  if (points.isNotEmpty) {
    minX = maxX = points.first[0];
    minY = maxY = points.first[1];
    for (final p in points) {
      if (p[0] < minX) minX = p[0];
      if (p[0] > maxX) maxX = p[0];
      if (p[1] < minY) minY = p[1];
      if (p[1] > maxY) maxY = p[1];
    }
  }
  d
    ..setFloat64(at, minX, Endian.little)
    ..setFloat64(at + 8, minY, Endian.little)
    ..setFloat64(at + 16, maxX, Endian.little)
    ..setFloat64(at + 24, maxY, Endian.little);
}

Uint8List _header(int shapeType, int lengthBytes, List<List<double>> points) {
  final h = ByteData(100)
    ..setInt32(0, 9994, Endian.big)
    ..setInt32(24, lengthBytes ~/ 2, Endian.big)
    ..setInt32(28, 1000, Endian.little)
    ..setInt32(32, shapeType, Endian.little);
  _writeBox(h, 36, points);
  return h.buffer.asUint8List();
}

/// Potong [s] menjadi paling banyak [max] byte UTF-8 tanpa memotong karakter.
List<int> _utf8Cut(String s, int max) {
  final bytes = utf8.encode(s);
  if (bytes.length <= max) return bytes;
  var end = max;
  // Byte lanjutan UTF-8 berpola 10xxxxxx: mundur ke awal karakter.
  while (end > 0 && (bytes[end] & 0xC0) == 0x80) {
    end--;
  }
  return bytes.sublist(0, end);
}

/// `.dbf` dBASE III: kolom teks `C` (≤254 byte UTF-8) dan angka `N` (bulat).
List<int> _dbf(List<String> names, List<bool> counts, List<List<_Attribute>> rows) {
  final cells = [
    for (final row in rows)
      [
        for (var i = 0; i < row.length; i++)
          counts[i]
              ? ascii.encode(row[i].value.toString())
              : _utf8Cut(row[i].value as String, _maxText),
      ],
  ];
  final widths = [
    for (var i = 0; i < names.length; i++)
      counts[i]
          ? 10
          : cells.fold<int>(1, (w, r) => r[i].length > w ? r[i].length : w),
  ];
  final headerLength = 32 + 32 * names.length + 1;
  final recordLength = 1 + widths.fold<int>(0, (a, b) => a + b);
  final now = DateTime.now();
  final header = ByteData(32)
    ..setUint8(0, 0x03)
    ..setUint8(1, now.year - 1900)
    ..setUint8(2, now.month)
    ..setUint8(3, now.day)
    ..setUint32(4, rows.length, Endian.little)
    ..setUint16(8, headerLength, Endian.little)
    ..setUint16(10, recordLength, Endian.little);
  final out = BytesBuilder(copy: false)..add(header.buffer.asUint8List());
  for (var i = 0; i < names.length; i++) {
    final field = Uint8List(32);
    field.setAll(0, ascii.encode(names[i]));
    field[11] = (counts[i] ? 'N' : 'C').codeUnitAt(0);
    field[16] = widths[i];
    out.add(field);
  }
  out.addByte(0x0D);
  for (final row in cells) {
    out.addByte(0x20);
    for (var i = 0; i < row.length; i++) {
      final cell = Uint8List(widths[i])..fillRange(0, widths[i], 0x20);
      if (counts[i]) {
        cell.setAll(widths[i] - row[i].length, row[i]); // angka rata kanan
      } else {
        cell.setAll(0, row[i]);
      }
      out.add(cell);
    }
  }
  out.addByte(0x1A);
  return out.takeBytes();
}
