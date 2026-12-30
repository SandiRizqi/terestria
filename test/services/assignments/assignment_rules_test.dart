import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/assignment.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/services/assignments/assignment_rules.dart';

Assignment assignment({
  AssignmentStatus status = AssignmentStatus.active,
  String? startsOn,
  String? dueOn,
  bool autoClose = false,
}) =>
    Assignment(
        id: 'a', name: 'A', projectId: 'p', codeField: 'Patok ID',
        status: status, startsOn: startsOn, dueOn: dueOn, autoClose: autoClose);

AssignmentTarget target({
  String id = 't1',
  String code = 'P1',
  TargetStatus status = TargetStatus.todo,
  String? doneBy,
  String? assignee,
  bool cancelled = false,
}) =>
    AssignmentTarget(
        id: id, code: code, status: status, doneBy: doneBy, assigneeName: assignee, cancelled: cancelled);

GeoData record({String? targetId, String? code, bool synced = false}) => GeoData(
    id: 'g', projectId: 'p', formData: {'Patok ID': code}, points: const [],
    createdAt: DateTime(2027), updatedAt: DateTime(2027), isSynced: synced, targetId: targetId);

void main() {
  final now = DateTime.parse('2027-01-10T10:00:00+07:00');

  group('tabel kasus server', () {
    final cases = jsonDecode(File('test/fixtures/assignment_status_cases.json').readAsStringSync());
    for (final c in cases['assignment'] as List) {
      if (c['status'] == 'draft') continue; // tidak pernah dikirim ke HP
      test('batas jarak dari server; server lama memakai 30 m', () {
    int of(Map<String, dynamic> extra) =>
        Assignment.fromJson({'id': 'a', 'projectId': 'p', 'status': 'active', ...extra}).maxDistance;
    expect(of({'maxDistance': 75}), 75);
    expect(of({}), 30);
  });

  test(c['name'], () {
        final a = Assignment.fromJson({
          'id': 'a', 'projectId': 'p', 'status': c['status'], 'dueOn': c['due'], 'autoClose': c['autoClose'],
        });
        final at = DateTime.parse(c['now']);
        expect(currentStatus(a, at).name, c['current']);
        expect(isOverdue(a, at), c['overdue']);
      });
    }

    test('semua status target server dikenal', () {
      for (final c in cases['target'] as List) {
        final read = Assignment.targetStatus(c['status']);
        expect(read == TargetStatus.todo, c['status'] == 'todo', reason: c['status']);
      }
    });
  });

  test('status tugas yang belum dikenal app: terlihat, tapi tidak bisa direkam', () {
    final a = Assignment.fromJson({'id': 'a', 'projectId': 'p', 'status': 'archived'});
    expect(recordBlock(a, target(), 'budi', now), isNotNull);
  });

  test('boleh merekam atau tidak, beserta alasannya', () {
    String? block(Assignment a, [AssignmentTarget? t]) => recordBlock(a, t ?? target(), 'Budi', now);
    expect(block(assignment()), isNull);
    expect(block(assignment(startsOn: '2027-01-10')), isNull);
    expect(block(assignment(startsOn: '2027-01-11')), 'Starts on 11 Jan 2027.');
    expect(block(assignment(status: AssignmentStatus.paused)), contains('paused'));
    expect(block(assignment(status: AssignmentStatus.completed)), contains('closed'));
    expect(block(assignment(status: AssignmentStatus.cancelled)), contains('cancelled'));
    expect(block(assignment(dueOn: '2027-01-09', autoClose: true)), contains('closed'));
    expect(block(assignment(dueOn: '2027-01-09')), isNull); // terlambat tetap bisa dikerjakan
    expect(block(assignment(), target(assignee: 'budi ')), isNull);
    expect(block(assignment(), target(assignee: 'andi')), 'Assigned to andi.');
    expect(block(assignment(), target(cancelled: true)), contains('removed'));
  });

  test('merekam lagi target yang sudah ada datanya minta konfirmasi', () {
    expect(recordAgainWarning(target(), 'budi'), isNull);
    expect(recordAgainWarning(target(status: TargetStatus.rejected), 'budi'), isNull);
    expect(recordAgainWarning(target(status: TargetStatus.submitted, doneBy: 'andi'), 'budi'),
        startsWith('andi already'));
    expect(recordAgainWarning(target(status: TargetStatus.submitted, doneBy: 'Budi'), 'budi'),
        startsWith('You already'));
  });

  test('titik yang belum terkirim tampil "sending", yang sudah terkirim mengikuti server', () {
    TargetStatus status(GeoData r, [TargetStatus from = TargetStatus.todo]) =>
        withLocalRecords(assignment(), [target(status: from)], [r], 'budi').single.status;
    expect(status(record(targetId: 't1')), TargetStatus.sending);
    expect(status(record(targetId: 't2', code: 'P1')), TargetStatus.todo); // targetId menang
    expect(status(record(code: 'P1')), TargetStatus.sending);
    expect(status(record(targetId: 't1', synced: true)), TargetStatus.todo);
    expect(status(record(targetId: 't1'), TargetStatus.approved), TargetStatus.approved);
  });

  test('progres: ditolak harus didatangi lagi, target batal tidak dihitung', () {
    final p = progressOf([
      target(status: TargetStatus.approved),
      target(status: TargetStatus.sending),
      target(status: TargetStatus.reportedElsewhere),
      target(status: TargetStatus.rejected),
      target(),
      target(cancelled: true),
    ]);
    expect(p, (done: 3, total: 5));
    expect(progressOfCounts({TargetStatus.todo: 2, TargetStatus.submitted: 3}), (done: 3, total: 5));
  });

  test('P2 sebelum P10', () {
    expect(['P10', 'p2', 'P1 (2)', 'P1']..sort(compareCodes), ['P1', 'P1 (2)', 'p2', 'P10']);
  });
}
