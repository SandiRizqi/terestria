import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'raised_surface.dart';

/// Warna layar mode terang, tetap `const` untuk [AppTheme.lightTheme] dan nilai bawaan.
abstract final class LightPalette {
  static const Color textPrimary = Color(0xFF1F2937);
  static const Color textSecondary = Color(0xFF6B7280);
  static const Color cardBackground = Colors.white;
  static const Color scaffoldBackground = Color(0xFFF9FAFB);
  static const Color inputBackground = Color(0xFFF3F4F6);
  static const Color borderColor = Color(0xFFE5E7EB);
  static const Color primarySoft = Color(0xFFDCFCE7);
  static const Color warningSoft = Color(0xFFFEF3C7);
}

/// Bangun ulang seluruh widget, untuk token [AppTheme] yang dibaca saat build (ganti mode gelap).
void rebuildAllElements() {
  final root = WidgetsBinding.instance.rootElement;
  if (root == null) return;
  void visit(Element e) {
    e.markNeedsBuild();
    e.visitChildren(visit);
  }

  root.visitChildren(visit);
}

class AppTheme {
  // Modern Green Color Palette
  static const Color primaryGreen = Color.fromARGB(255, 1, 130, 50); // Emerald Green
  static const Color lightGreen = Color.fromARGB(255, 89, 236, 131); // Light Green
  static const Color darkGreen = Color(0xFF047857); // Dark Green
  static const Color accentGreen = Color.fromARGB(255, 2, 158, 62); // Emerald Green

  // Accent color used by the Analysis Report screens.
  static const Color primaryBlue = Color(0xFF2494D4);

  static const Color primaryColor = primaryGreen;
  static const Color secondaryColor = lightGreen;
  static const Color errorColor = Color(0xFFEF4444);
  static const Color successColor = Color(0xFF10B981);
  static const Color warningColor = Color(0xFFF59E0B);
  
  /// Latar status penuh untuk teks putih (snackbar, label); kontras minimal 4.5 di kedua mode.
  static const Color successFill = primaryGreen;
  static const Color warningFill = Color(0xFFB45309);
  static const Color errorFill = Color(0xFFB91C1C);
  static const Color infoFill = Color(0xFF0B6396);

  // ── Mode gelap (tasks/spec-locimap-port.md P3) ──
  /// Mode gelap yang tampil, diatur [SettingsService] dari Settings → Theme. Token layar di bawah
  /// membaca nilai ini, jadi layar yang memakai `AppTheme.textPrimary`, `AppTheme.cardBackground`,
  /// … ikut gelap. Saat berubah, `main.dart` membangun ulang seluruh widget ([rebuildAllElements]).
  static final ValueNotifier<bool> darkMode = ValueNotifier(false);
  static bool get isDark => darkMode.value;
  static Color _pick(Color light, Color dark) => darkMode.value ? dark : light;

  // Text Colors
  static Color get textPrimary => _pick(LightPalette.textPrimary, const Color(0xFFF3F4F6));
  static Color get textSecondary => _pick(LightPalette.textSecondary, _darkTextSecondary);
  static const Color textLight = Colors.white;
  /// Isian gelap untuk tombol/chip terpilih dengan teks putih (tinta di mode terang, abu terang
  /// di mode gelap supaya tetap beda dari kartu dan teks putih tetap terbaca).
  static Color get inkFill => _pick(LightPalette.textPrimary, const Color(0xFF4B5563));
  /// Hijau untuk teks/ikon di atas latar halaman/kartu: lebih terang di mode gelap supaya terbaca.
  /// Latar tombol dan isian tetap [primaryGreen].
  static Color get primaryText => _pick(primaryGreen, const Color(0xFF4ADE80));

  /// Teks/ikon status di atas kartu atau latar status yang lembut: lebih terang di mode gelap.
  /// Ikon status bar di atas latar halaman (bukan peta): terang di mode gelap.
  static SystemUiOverlayStyle get statusBarStyle =>
      isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;

  static Color get successText => _pick(darkGreen, const Color(0xFF4ADE80));
  static Color get warningText => _pick(const Color(0xFFB45309), const Color(0xFFFBBF24));
  static Color get errorText => _pick(const Color(0xFFB91C1C), const Color(0xFFFCA5A5));
  /// [color] digeser terangnya sampai terbaca sebagai teks/ikon di atas kartu. Untuk warna yang
  /// datang dari pemanggil (lencana, ubin ikon, avatar).
  static Color readable(Color color) {
    final bg = cardBackground.computeLuminance();
    final toward = isDark ? Colors.white : Colors.black;
    for (var t = 0.0; t < 1; t += 0.05) {
      final c = Color.lerp(color, toward, t)!;
      final l = c.computeLuminance();
      final contrast = isDark ? (l + 0.05) / (bg + 0.05) : (bg + 0.05) / (l + 0.05);
      if (contrast >= 5.5) return c;
    }
    return toward;
  }

  static Color get infoText => _pick(const Color(0xFF0B6396), const Color(0xFF7CC4EE));

  // Background Colors
  static Color get cardBackground => _pick(LightPalette.cardBackground, _darkCard);
  static Color get scaffoldBackground => _pick(LightPalette.scaffoldBackground, _darkBackground);
  static Color get inputBackground => _pick(LightPalette.inputBackground, _darkInput);
  /// Garis tipis kartu dan pemisah.
  static Color get borderColor => _pick(LightPalette.borderColor, _darkBorder);
  /// Latar lembut warna utama / peringatan (chip, kotak terpilih).
  static Color get primarySoft => _pick(LightPalette.primarySoft, const Color(0xFF14361F));
  static Color get warningSoft => _pick(LightPalette.warningSoft, const Color(0xFF3B2A0A));

  // Map Colors
  static const Color pointColor = Color(0xFFEF4444); // Red
  static const Color lineColor = Color(0xFF3B82F6); // Blue
  static const Color polygonColor = primaryGreen;
  static const Color currentLocationColor = Color(0x4D10B981); // 30% opacity green
  
  // Border Radius
  static const double borderRadiusSmall = 8.0;
  static const double borderRadiusMedium = 12.0;
  static const double borderRadiusLarge = 20.0;
  static const double borderRadiusXLarge = 24.0;
  
  // Spacing
  static const double spacingXSmall = 4.0;
  static const double spacingSmall = 8.0;
  static const double spacingMedium = 16.0;
  static const double spacingLarge = 24.0;
  static const double spacingXLarge = 32.0;
  
  // Elevation
  static const double elevationLow = 0.0;
  static const double elevationMedium = 2.0;
  static const double elevationHigh = 8.0;

  /// Gaya teks komponen. Tanpa nama font, judul AppBar dan label tombol memakai font bawaan HP
  /// sementara isi halaman memakai Inter.
  static TextStyle _inter(double? size, FontWeight weight, [Color? color]) =>
      GoogleFonts.inter(fontSize: size, fontWeight: weight, color: color);

  /// Jarak dialog ke tepi layar (bawaan Flutter 40 membuat isinya sempit di HP) dan di sekitar
  /// tombolnya. Jarak judul dan isi ada di `AppAlertDialog`.
  static const _dialogInset = EdgeInsets.symmetric(horizontal: 16, vertical: 24);
  static const _dialogActions = EdgeInsets.fromLTRB(12, 4, 12, 12);

  static final FilledButtonThemeData _filledButtonTheme = FilledButtonThemeData(
    style: raisedButtonStyle(FilledButton.styleFrom(
      minimumSize: const Size(64, 48),
      textStyle: _inter(15, FontWeight.w600),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(borderRadiusMedium),
      ),
    )),
  );

  static SnackBarThemeData _snackBarTheme(Color background) => SnackBarThemeData(
        backgroundColor: background,
        contentTextStyle: _inter(14, FontWeight.w400, textLight),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadiusMedium),
        ),
        behavior: SnackBarBehavior.floating,
      );

  static ThemeData lightTheme = ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: primaryGreen,
      primary: primaryGreen,
      onPrimary: textLight,
      secondary: lightGreen,
      surface: Colors.white,
      brightness: Brightness.light,
    ),
    useMaterial3: true,
    scaffoldBackgroundColor: LightPalette.scaffoldBackground,
    textTheme: GoogleFonts.interTextTheme().copyWith(
      displayLarge: GoogleFonts.inter(fontWeight: FontWeight.w700),
      displayMedium: GoogleFonts.inter(fontWeight: FontWeight.w700),
      displaySmall: GoogleFonts.inter(fontWeight: FontWeight.w600),
      headlineLarge: GoogleFonts.inter(fontWeight: FontWeight.w700),
      headlineMedium: GoogleFonts.inter(fontWeight: FontWeight.w600),
      headlineSmall: GoogleFonts.inter(fontWeight: FontWeight.w600),
      titleLarge: GoogleFonts.inter(fontWeight: FontWeight.w600),
      titleMedium: GoogleFonts.inter(fontWeight: FontWeight.w500),
      titleSmall: GoogleFonts.inter(fontWeight: FontWeight.w500),
      bodyLarge: GoogleFonts.inter(fontWeight: FontWeight.w400),
      bodyMedium: GoogleFonts.inter(fontWeight: FontWeight.w400),
      bodySmall: GoogleFonts.inter(fontWeight: FontWeight.w400),
      labelLarge: GoogleFonts.inter(fontWeight: FontWeight.w600),
      labelMedium: GoogleFonts.inter(fontWeight: FontWeight.w500),
      labelSmall: GoogleFonts.inter(fontWeight: FontWeight.w500),
    ),
    
    // AppBar Theme - Modern gradient style
    appBarTheme: AppBarTheme(
      elevation: 0,
      centerTitle: false,
      backgroundColor: primaryGreen,
      foregroundColor: textLight,
      iconTheme: const IconThemeData(color: textLight),
      titleTextStyle: _inter(18, FontWeight.w700, textLight),
    ),
    
    // Card Theme - Elevated modern cards
    cardTheme: CardThemeData(
      elevation: elevationMedium,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(borderRadiusMedium),
      ),
      color: LightPalette.cardBackground,
      shadowColor: Colors.black.withOpacity(0.1),
    ),
    
    // Input Decoration Theme - Modern flat inputs
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(borderRadiusMedium),
        borderSide: BorderSide(color: Colors.grey.shade300),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(borderRadiusMedium),
        borderSide: BorderSide(color: Colors.grey.shade300),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(borderRadiusMedium),
        borderSide: const BorderSide(color: primaryGreen, width: 2),
      ),
      filled: true,
      fillColor: LightPalette.inputBackground,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: spacingMedium,
        vertical: spacingMedium,
      ),
    ),
    
    // Elevated Button Theme - Modern rounded buttons
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: raisedButtonStyle(ElevatedButton.styleFrom(
        backgroundColor: primaryGreen,
        foregroundColor: textLight,
        padding: const EdgeInsets.symmetric(
          horizontal: spacingLarge,
          vertical: spacingMedium,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadiusMedium),
        ),
        textStyle: _inter(16, FontWeight.w600),
      )),
    ),
    
    filledButtonTheme: _filledButtonTheme,

    // Outlined Button Theme
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: primaryGreen,
        side: const BorderSide(color: primaryGreen, width: 1.5),
        padding: const EdgeInsets.symmetric(
          horizontal: spacingLarge,
          vertical: spacingMedium,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadiusMedium),
        ),
      ),
    ),
    
    // Text Button Theme
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: primaryGreen,
        padding: const EdgeInsets.symmetric(
          horizontal: spacingMedium,
          vertical: spacingSmall,
        ),
      ),
    ),
    
    // Icon Button Theme
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: primaryGreen,
        padding: const EdgeInsets.all(spacingSmall),
      ),
    ),
    
    // FAB Theme - Circular modern FAB
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      elevation: 4,
      backgroundColor: primaryGreen,
      foregroundColor: textLight,
      shape: RaisedBorder(28, strength: 0.14),
    ),
    
    // Dialog Theme
    dialogTheme: DialogThemeData(
      elevation: elevationHigh,
      backgroundColor: LightPalette.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(borderRadiusLarge),
      ),
      insetPadding: _dialogInset,
      actionsPadding: _dialogActions,
      clipBehavior: Clip.antiAlias,
      titleTextStyle: _inter(18, FontWeight.w700, LightPalette.textPrimary),
      contentTextStyle: _inter(14, FontWeight.w400, LightPalette.textPrimary).copyWith(height: 1.4),
    ),
    
    // Bottom Sheet Theme
    bottomSheetTheme: const BottomSheetThemeData(
      elevation: elevationHigh,
      backgroundColor: LightPalette.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(borderRadiusLarge),
        ),
      ),
    ),
    
    // Chip Theme
    chipTheme: ChipThemeData(
      backgroundColor: lightGreen.withOpacity(0.2),
      labelStyle: _inter(13, FontWeight.w500, darkGreen),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(borderRadiusSmall),
      ),
    ),
    
    // Divider Theme
    dividerTheme: DividerThemeData(
      color: Colors.grey.shade200,
      thickness: 1,
      space: spacingMedium,
    ),
    
    // Progress Indicator Theme
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: primaryGreen,
    ),
    
    // Slider Theme
    sliderTheme: SliderThemeData(
      activeTrackColor: primaryGreen,
      inactiveTrackColor: Colors.grey.shade300,
      thumbColor: primaryGreen,
      overlayColor: primaryGreen.withOpacity(0.2),
    ),
    
    // Switch Theme
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return primaryGreen;
        }
        return Colors.grey;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return primaryGreen.withOpacity(0.5);
        }
        return Colors.grey.shade300;
      }),
    ),

    snackBarTheme: _snackBarTheme(LightPalette.textPrimary),
  );

  // Dark theme surface colors
  static const Color _darkSurface = Color(0xFF1F2937);
  static const Color _darkBackground = Color(0xFF111827);
  static const Color _darkCard = Color(0xFF1F2937);
  static const Color _darkInput = Color(0xFF374151);
  static const Color _darkBorder = Color(0xFF374151);
  static const Color _darkTextSecondary = Color(0xFF9CA3AF);

  static ThemeData darkTheme = ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: primaryGreen,
      primary: primaryGreen,
      onPrimary: textLight,
      secondary: lightGreen,
      brightness: Brightness.dark,
      surface: _darkSurface,
    ),
    // Tanpa ini Material memakai colorScheme.surface (warna kartu) sebagai
    // primaryColor tema gelap, jadi `Theme.of(context).primaryColor` hilang.
    primaryColor: primaryGreen,
    useMaterial3: true,
    scaffoldBackgroundColor: _darkBackground,
    textTheme: GoogleFonts.interTextTheme(ThemeData.dark().textTheme).copyWith(
      displayLarge: GoogleFonts.inter(fontWeight: FontWeight.w700),
      displayMedium: GoogleFonts.inter(fontWeight: FontWeight.w700),
      headlineLarge: GoogleFonts.inter(fontWeight: FontWeight.w700),
      headlineMedium: GoogleFonts.inter(fontWeight: FontWeight.w600),
      titleLarge: GoogleFonts.inter(fontWeight: FontWeight.w600),
      titleMedium: GoogleFonts.inter(fontWeight: FontWeight.w500),
      bodyLarge: GoogleFonts.inter(fontWeight: FontWeight.w400),
      bodyMedium: GoogleFonts.inter(fontWeight: FontWeight.w400),
      labelLarge: GoogleFonts.inter(fontWeight: FontWeight.w600),
    ),

    appBarTheme: AppBarTheme(
      elevation: 0,
      centerTitle: false,
      backgroundColor: _darkSurface,
      foregroundColor: textLight,
      iconTheme: const IconThemeData(color: textLight),
      titleTextStyle: _inter(18, FontWeight.w700, textLight),
    ),

    cardTheme: CardThemeData(
      elevation: elevationLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(borderRadiusMedium),
        side: const BorderSide(color: _darkBorder, width: 0.5),
      ),
      color: _darkCard,
    ),

    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(borderRadiusMedium),
        borderSide: const BorderSide(color: _darkBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(borderRadiusMedium),
        borderSide: const BorderSide(color: _darkBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(borderRadiusMedium),
        borderSide: const BorderSide(color: primaryGreen, width: 2),
      ),
      filled: true,
      fillColor: _darkInput,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: spacingMedium,
        vertical: spacingMedium,
      ),
      labelStyle: const TextStyle(color: _darkTextSecondary),
      hintStyle: const TextStyle(color: _darkTextSecondary),
    ),

    elevatedButtonTheme: ElevatedButtonThemeData(
      style: raisedButtonStyle(ElevatedButton.styleFrom(
        backgroundColor: primaryGreen,
        foregroundColor: textLight,
        padding: const EdgeInsets.symmetric(
          horizontal: spacingLarge,
          vertical: spacingMedium,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadiusMedium),
        ),
        textStyle: _inter(16, FontWeight.w600),
      )),
    ),

    filledButtonTheme: _filledButtonTheme,

    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: lightGreen,
        side: const BorderSide(color: primaryGreen, width: 1.5),
        padding: const EdgeInsets.symmetric(
          horizontal: spacingLarge,
          vertical: spacingMedium,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadiusMedium),
        ),
      ),
    ),

    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: lightGreen,
        padding: const EdgeInsets.symmetric(
          horizontal: spacingMedium,
          vertical: spacingSmall,
        ),
      ),
    ),

    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: lightGreen,
        padding: const EdgeInsets.all(spacingSmall),
      ),
    ),

    floatingActionButtonTheme: FloatingActionButtonThemeData(
      elevation: 4,
      backgroundColor: primaryGreen,
      foregroundColor: textLight,
      shape: RaisedBorder(28, strength: 0.14),
    ),

    dialogTheme: DialogThemeData(
      elevation: elevationHigh,
      backgroundColor: _darkCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(borderRadiusLarge)),
      ),
      insetPadding: _dialogInset,
      actionsPadding: _dialogActions,
      clipBehavior: Clip.antiAlias,
      titleTextStyle: _inter(18, FontWeight.w700, const Color(0xFFF3F4F6)),
      contentTextStyle: _inter(14, FontWeight.w400, const Color(0xFFF3F4F6)).copyWith(height: 1.4),
    ),

    bottomSheetTheme: const BottomSheetThemeData(
      elevation: elevationHigh,
      backgroundColor: _darkCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(borderRadiusLarge),
        ),
      ),
    ),

    chipTheme: ChipThemeData(
      backgroundColor: primaryGreen.withOpacity(0.15),
      labelStyle: _inter(13, FontWeight.w500, lightGreen),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(borderRadiusSmall),
      ),
    ),

    dividerTheme: const DividerThemeData(
      color: _darkBorder,
      thickness: 0.5,
      space: spacingMedium,
    ),

    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: primaryGreen,
    ),

    sliderTheme: SliderThemeData(
      activeTrackColor: primaryGreen,
      inactiveTrackColor: _darkBorder,
      thumbColor: primaryGreen,
      overlayColor: primaryGreen.withOpacity(0.2),
    ),

    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return primaryGreen;
        return _darkTextSecondary;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return primaryGreen.withOpacity(0.5);
        }
        return _darkBorder;
      }),
    ),

    popupMenuTheme: const PopupMenuThemeData(
      color: _darkCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(borderRadiusMedium)),
      ),
    ),

    snackBarTheme: _snackBarTheme(_darkInput),
  );
  
  // Helper method for gradient backgrounds
  static LinearGradient get primaryGradient => const LinearGradient(
    colors: [primaryGreen, accentGreen],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  
  static LinearGradient get lightGradient => LinearGradient(
    colors: [lightGreen.withOpacity(0.1), primaryGreen.withOpacity(0.05)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  
  // ── Premium Container Decorations ──
  
  static BoxDecoration get getCardDecoration => BoxDecoration(
    color: cardBackground,
    borderRadius: BorderRadius.circular(borderRadiusMedium),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withOpacity(0.04),
        blurRadius: 10,
        offset: const Offset(0, 4),
      ),
      BoxShadow(
        color: Colors.black.withOpacity(0.02),
        blurRadius: 4,
        offset: const Offset(0, 2),
      ),
    ],
  );

  static BoxDecoration get getBottomSheetDecoration => BoxDecoration(
    color: cardBackground,
    borderRadius: const BorderRadius.vertical(top: Radius.circular(borderRadiusLarge)),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withOpacity(0.08),
        blurRadius: 20,
        offset: const Offset(0, -4),
      ),
    ],
  );
}
