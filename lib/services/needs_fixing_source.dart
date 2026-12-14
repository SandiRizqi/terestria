import '../utils/needs_fixing.dart';
import 'auth_service.dart';
import 'storage_service.dart';

/// Sumber daftar "Needs fixing" (tasks/spec-sync-needs-fixing.md): calon dari SQLite, disaring
/// ke titik milik user yang login.
class NeedsFixingSource {
  const NeedsFixingSource();

  Future<List<FixItem>> load() async {
    final candidates = await StorageService().loadNeedsFixingCandidates();
    final user = await AuthService().getUser();
    return needsFixing(candidates, user?.username);
  }

  Future<int> count() async => (await load()).length;
}
