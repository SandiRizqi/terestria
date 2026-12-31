/// iOS bisa memindahkan folder app saat pembaruan, jadi alamat berkas yang disimpan lengkap (foto,
/// layer) menunjuk folder lama. Berkasnya sendiri ikut pindah; hanya bagian folder app di alamatnya
/// yang diganti. Android tidak terpengaruh.
class IosContainer {
  static final _container = RegExp(r'/Containers/Data/Application/[0-9A-Fa-f-]{36}/');
  static String? _current;

  /// [documentsPath]: folder dokumen app saat ini. Panggil sebelum data lokal dibaca.
  static void init(String documentsPath) =>
      _current = _container.firstMatch('$documentsPath/')?.group(0);

  /// [text] (alamat berkas, atau JSON berisi alamat) dengan folder app yang sekarang.
  static String relocate(String text) {
    final current = _current;
    return current == null ? text : text.replaceAll(_container, current);
  }
}
