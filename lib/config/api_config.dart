class ApiConfig {
  // Base URL backend
  static const String baseUrl = 'https://django.tap-agri.com';

  /// Akar API mobile. Endpoint ditulis '/mobile/…' dan '/mobile' diganti akar
  /// ini (lihat [url]). App lewat gateway apis.tap-agri.com, yang meneruskan
  /// /terestria/* ke root Django → akar = /terestria/mobile. Langsung ke
  /// Django (tanpa gateway): '$baseUrl/mobile'.
  /// Cek gateway: GET '<apiRoot>/ping/' harus menjawab "path": "/mobile/ping/".
  static const String apiRoot = 'https://apis.tap-agri.com/terestria/mobile';

  // App memanggil semua endpoint backend lewat /mobile/* (web memakai path
  // lama /loginldap/, /uploadfile/, /api/palmanalisis/*).
  static const String loginEndpoint = '/mobile/loginldap/';
  static String get authUrl => url(loginEndpoint);

  static const String bundleName = 'io.github.sandirizqi.terestria';

  static const String appVersion = '4.4.10';

  /// User-Agent untuk unduhan tile: nama app, versi, dan kontak (kebijakan
  /// tile OpenStreetMap mewajibkan UA spesifik yang bisa dihubungi).
  static const String tileUserAgent =
      'Terestria/$appVersion ($bundleName; +https://github.com/SandiRizqi/terestria)';

  // Endpoints
  static const String syncDataEndpoint = '/mobile/geodata/';
  static const String syncProjectEndpoint = '/mobile/projects/';
  static const String userSearchEndpoint = '/mobile/users/search/';
  static const String uploadFileEndpoint = '/mobile/uploadfile/';

  /// Cek server menjawab (root router DRF; 200/401 = server hidup).
  static const String connectionCheckEndpoint = '/mobile/';

  // PalmAnalisis (Analysis Report) endpoints — same host as baseUrl
  static const String analysisTypesEndpoint = '/mobile/palmanalisis/types/';
  static String analysisCompaniesEndpoint(String typeCode) =>
      '/mobile/palmanalisis/types/$typeCode/companies/';
  static String analysisFilesEndpoint(String typeCode, int companyId) =>
      '/mobile/palmanalisis/types/$typeCode/companies/$companyId/files/';
  static String analysisFileDetailEndpoint(int fileId) =>
      '/mobile/palmanalisis/files/$fileId/';

  // Road data (navigation) endpoints
  static const String roadsCompaniesEndpoint = '/mobile/roads/companies/';
  static const String roadsOsmEndpoint = '/mobile/roads/osm/';
  
  // FCM Token Endpoints
  static const String fcmTokenRegisterEndpoint = '/mobile/fcm-tokens/register/';
  static const String fcmTokenListEndpoint = '/mobile/fcm-tokens/';
  static const String fcmTokenDeactivateByDeviceEndpoint = '/mobile/fcm-tokens/deactivate_by_device/';
  static const String fcmTokenDeactivateAllEndpoint = '/mobile/fcm-tokens/deactivate_all/';
  
  // Timeout settings
  /// Batas satu request JSON (koneksi + respons). Dulu 300 dtk → di sinyal
  /// lemah app tampak macet 5 menit sebelum gagal. 90 dtk masih cukup untuk
  /// satu halaman pull berisi track panjang di jaringan ±64 kbps.
  static const Duration requestTimeout = Duration(seconds: 90);

  /// Login: user menunggu di layar login → gagal cepat & beri pesan jelas.
  static const Duration loginTimeout = Duration(seconds: 30);

  /// Nama lama dipertahankan untuk kompatibilitas; kini = [requestTimeout].
  static const Duration connectionTimeout = requestTimeout;

  /// Timeout upload bawaan bila ukuran file tak diketahui.
  static const Duration uploadTimeout = Duration(seconds: 120);

  /// Timeout upload berdasar ukuran file: 30 dtk dasar + waktu kirim pada
  /// ±8 KB/s (≈64 kbps, sinyal lapangan buruk), dibatasi 60 dtk–10 menit.
  /// Foto 500 KB → ±90 dtk; foto PNG lama 5 MB → 10 menit (bukan gagal di 120 dtk).
  static Duration uploadTimeoutFor(int bytes) {
    final seconds = 30 + (bytes / (8 * 1024)).ceil();
    return Duration(seconds: seconds.clamp(60, 600));
  }
  
  // API Keys (jika diperlukan)
  static const String? apiKey = null; // Ganti dengan API key Anda
  
  // Headers default
  static Map<String, String> get defaultHeaders => {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
    if (apiKey != null) 'Authorization': 'Token $apiKey',
  };
  
  // Full URL helper
  static String getFullUrl(String endpoint) => url(endpoint);

  static const String _mobilePrefix = '/mobile';

  /// URL lengkap endpoint backend '/mobile/…' di [apiRoot].
  static String url(String endpoint) => urlFor(apiRoot, endpoint);

  /// '/mobile' di depan [endpoint] diganti [root] (mis. gateway
  /// 'https://apis.tap-agri.com/terestria'). Endpoint lain (tidak diharapkan;
  /// dijaga test) tetap di host [baseUrl].
  static String urlFor(String root, String endpoint) {
    if (endpoint == _mobilePrefix || endpoint.startsWith('$_mobilePrefix/') ||
        endpoint.startsWith('$_mobilePrefix?')) {
      return '$root${endpoint.substring(_mobilePrefix.length)}';
    }
    return '$baseUrl$endpoint';
  }

  /// URL tile untuk diambil dari jaringan. Basemap cloud yang tersimpan dengan
  /// proxyUrl lama ('<host>/mobile/proxy?tile=…') diarahkan ke [apiRoot];
  /// URL lain tidak diubah. Cache tile dikunci per basemap, bukan per URL.
  static String tileUrl(String template) => tileUrlFor(apiRoot, template);

  static String tileUrlFor(String root, String template) {
    const marker = '$_mobilePrefix/proxy?';
    final i = template.indexOf(marker);
    if (i < 0 || !template.startsWith('http')) return template;
    return '$root${template.substring(i + _mobilePrefix.length)}';
  }
}
