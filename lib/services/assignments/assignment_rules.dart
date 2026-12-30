import '../../models/assignment.dart';
import '../../models/geo_data_model.dart';
import '../../widgets/map/tools/measure_math.dart' show haversineMeters;
import '../project_rules.dart' show maxFixAge;

/// Aturan penugasan di HP. Salinan `assignments/rules.py` di server untuk dipakai offline;
/// `test/fixtures/assignment_status_cases.json` sama dengan milik server.

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec', //
];

/// Hari ini menurut WIB sebagai `YYYY-MM-DD`, tanpa bergantung pada zona waktu HP.
String todayWib(DateTime now) =>
    now.toUtc().add(const Duration(hours: 7)).toIso8601String().substring(0, 10);

/// `2027-01-10` → `10 Jan 2027`; teks lain dikembalikan apa adanya.
String formatDay(String day) {
  final d = DateTime.tryParse(day);
  return d == null ? day : '${d.day} ${_months[d.month - 1]} ${d.year}';
}

bool _pastDue(Assignment a, DateTime now) =>
    a.dueOn != null && todayWib(now).compareTo(a.dueOn!) > 0;

bool isClosed(AssignmentStatus status) =>
    status == AssignmentStatus.completed || status == AssignmentStatus.cancelled;

/// Status sekarang, termasuk tutup otomatis yang terjadi saat HP offline.
AssignmentStatus currentStatus(Assignment a, DateTime now) =>
    !isClosed(a.status) && a.autoClose && _pastDue(a, now) ? AssignmentStatus.completed : a.status;

bool isOverdue(Assignment a, DateTime now) =>
    !isClosed(currentStatus(a, now)) && _pastDue(a, now);

/// Alasan seluruh tugas belum atau tidak lagi bisa dikerjakan; null = bisa.
String? assignmentBlock(Assignment a, DateTime now) => switch (currentStatus(a, now)) {
      AssignmentStatus.completed => 'This assignment is closed.',
      AssignmentStatus.cancelled => 'This assignment was cancelled.',
      AssignmentStatus.paused => 'This assignment is paused.',
      AssignmentStatus.active => a.startsOn != null && todayWib(now).compareTo(a.startsOn!) < 0
          ? 'Starts on ${formatDay(a.startsOn!)}.'
          : null,
    };

bool sameUser(String? a, String? b) =>
    a != null && b != null && a.trim().toLowerCase() == b.trim().toLowerCase();

/// Alasan tombol Record mati untuk [target]; null = boleh.
String? recordBlock(Assignment a, AssignmentTarget target, String? username, DateTime now) {
  final block = assignmentBlock(a, now);
  if (block != null) return block;
  if (target.cancelled) return 'This target was removed from the assignment.';
  if (target.assigneeName != null && !sameUser(target.assigneeName, username)) {
    return 'Assigned to ${target.assigneeName}.';
  }
  return null;
}

/// Konfirmasi sebelum merekam target yang sudah ada datanya; null = langsung rekam.
String? recordAgainWarning(AssignmentTarget target, String? username) {
  final who = target.doneBy == null
      ? 'Someone'
      : sameUser(target.doneBy, username)
          ? 'You'
          : target.doneBy!;
  return switch (target.status) {
    TargetStatus.todo || TargetStatus.rejected => null,
    TargetStatus.sending => 'You already recorded this target. It is waiting to be sent.',
    TargetStatus.submitted => '$who already recorded this target. It is waiting for review.',
    TargetStatus.approved => 'The record for this target is already approved.',
    TargetStatus.reportedElsewhere => 'This target was already reported on the web.',
  };
}

/// Jarak meter dari [from] ke target; null bila salah satunya belum punya posisi.
double? distanceTo(AssignmentTarget t, GeoPoint? from) => from == null || !t.hasPosition
    ? null
    : haversineMeters(from.latitude, from.longitude, t.latitude!, t.longitude!);

/// [phone] bila tidak lebih tua dari [maxFixAge].
GeoPoint? freshFix(GeoPoint? phone, DateTime now) =>
    phone != null && now.difference(phone.timestamp) <= maxFixAge ? phone : null;

/// Titik data target: lokasinya dari penugasan, bukan diukur ulang (akurasi 0). [phone] = posisi
/// HP sebagai bukti kehadiran.
GeoPoint targetPoint(AssignmentTarget t, {GeoPoint? phone, required DateTime now}) {
  return GeoPoint(
    latitude: t.latitude!,
    longitude: t.longitude!,
    accuracy: 0,
    timestamp: now,
    fromTarget: true,
    phoneLatitude: phone?.latitude,
    phoneLongitude: phone?.longitude,
    phoneAccuracy: phone?.accuracy,
  );
}

/// Jarak ke target bila melebihi [maxDistance] meter; null = cukup dekat, atau target tanpa
/// koordinat.
String? farWarning(AssignmentTarget target, GeoPoint phone, int maxDistance) {
  final d = distanceTo(target, phone);
  if (d == null || d <= maxDistance) return null;
  final far = d < 1000 ? '${d.round()} m' : '${(d / 1000).toStringAsFixed(1)} km';
  return 'You are $far from this target.';
}

/// Alasan form terkunci; null = boleh diisi.
String? formLock(AssignmentTarget target, GeoPoint? phone, int maxDistance) {
  if (!target.hasPosition) return null;
  if (phone == null) return 'Waiting for GPS. The form opens within $maxDistance m of this target.';
  final far = farWarning(target, phone, maxDistance);
  return far == null ? null : '$far The form opens within $maxDistance m.';
}

/// Target dengan status yang memperhitungkan titik di HP ini ([records]). Titik dicocokkan lewat
/// `targetId`, atau lewat isian kode untuk titik yang ditarik dari server.
List<AssignmentTarget> withLocalRecords(
    Assignment a, List<AssignmentTarget> targets, Iterable<GeoData> records, String? username) {
  final ids = <String>{}, codes = <String>{};
  for (final r in records) {
    if (r.isSynced) continue;
    if (r.targetId != null) {
      ids.add(r.targetId!);
    } else {
      final code = r.formData[a.codeField];
      if (code is String) codes.add(code);
    }
  }
  return [
    for (final t in targets)
      if (t.status != TargetStatus.approved && (ids.contains(t.id) || codes.contains(t.code)))
        t.withStatus(TargetStatus.sending, doneBy: username)
      else
        t,
  ];
}

/// Tidak perlu didatangi lagi.
bool isDone(TargetStatus s) => s != TargetStatus.todo && s != TargetStatus.rejected;

({int done, int total}) progressOf(Iterable<AssignmentTarget> targets) {
  final counted = targets.where((t) => !t.cancelled);
  return (done: counted.where((t) => isDone(t.status)).length, total: counted.length);
}

/// Progres dari jumlah server, untuk tugas yang targetnya belum diunduh.
({int done, int total}) progressOfCounts(Map<TargetStatus, int> counts) => (
      done: [for (final e in counts.entries) if (isDone(e.key)) e.value].fold(0, (a, b) => a + b),
      total: counts.values.fold(0, (a, b) => a + b),
    );

/// Urutan kode: `P2` sebelum `P10`.
int compareCodes(String a, String b) {
  final parts = RegExp(r'\d+|\D+');
  final left = parts.allMatches(a).map((m) => m[0]!).toList();
  final right = parts.allMatches(b).map((m) => m[0]!).toList();
  for (var i = 0; i < left.length && i < right.length; i++) {
    final x = BigInt.tryParse(left[i]), y = BigInt.tryParse(right[i]);
    final order = x != null && y != null
        ? x.compareTo(y)
        : left[i].toLowerCase().compareTo(right[i].toLowerCase());
    if (order != 0) return order;
  }
  return left.length.compareTo(right.length);
}
