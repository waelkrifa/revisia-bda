import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Couleurs du prototype RevisIA.
class Couleurs {
  static const primaire = Color(0xFF4F46E5);
  static const primaireClair = Color(0xFFEEF2FF);
  static const fond = Color(0xFFF7F8FA);
  static const surface = Colors.white;
  static const bordure = Color(0xFFE6E8EE);
  static const texte = Color(0xFF0F172A);
  static const texteSecondaire = Color(0xFF64748B);
  static const succes = Color(0xFF15803D);
  static const succesClair = Color(0xFFDCFCE7);
  static const alerte = Color(0xFFC2410C);
  static const alerteClair = Color(0xFFFFEDD5);
  static const erreur = Color(0xFFB91C1C);
  static const erreurClair = Color(0xFFFEE2E2);
  static const neutreClair = Color(0xFFF1F5F9);
  static const journalFond = Color(0xFF0F172A);
}

/// Dimensions communes.
class Mesures {
  static const rayonCarte = 16.0;
  static const rayonBouton = 10.0;
  static const hauteurBouton = 44.0;
  static const largeurBarreLaterale = 248.0;
  static const pointDeRupture = 900.0;
}

/// Polices : Inter (texte), Plus Jakarta Sans (titres), JetBrains Mono (SQL).
class Polices {
  static TextStyle titre(double taille, {FontWeight poids = FontWeight.w700, Color? couleur}) =>
      GoogleFonts.plusJakartaSans(fontSize: taille, fontWeight: poids, color: couleur ?? Couleurs.texte);

  static TextStyle code({double taille = 13, Color? couleur}) =>
      GoogleFonts.jetBrainsMono(fontSize: taille, color: couleur ?? Couleurs.texte);

  static TextStyle secondaire({double taille = 13}) =>
      GoogleFonts.inter(fontSize: taille, color: Couleurs.texteSecondaire);
}

/// Ombre très légère des cartes.
const ombreLegere = [
  BoxShadow(color: Color(0x0A0F172A), blurRadius: 8, offset: Offset(0, 2)),
];

ThemeData themeClair() {
  final base = ThemeData(useMaterial3: true, brightness: Brightness.light);
  // On n'utilise que la famille de police de google_fonts : ses fonctions
  // *TextTheme renvoient le TextTheme de package:material_ui, incompatible
  // avec celui de flutter/material utilisé par les autres paquets.
  final texte = base.textTheme.apply(
    fontFamily: GoogleFonts.inter().fontFamily,
    bodyColor: Couleurs.texte,
    displayColor: Couleurs.texte,
  );
  final formeBouton = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Mesures.rayonBouton));
  const tailleBouton = Size(64, Mesures.hauteurBouton);

  return base.copyWith(
    colorScheme: ColorScheme.fromSeed(
      seedColor: Couleurs.primaire,
      primary: Couleurs.primaire,
      surface: Couleurs.surface,
      error: Couleurs.erreur,
    ),
    scaffoldBackgroundColor: Couleurs.fond,
    textTheme: texte.copyWith(
      headlineMedium: Polices.titre(26),
      headlineSmall: Polices.titre(22),
      titleLarge: Polices.titre(18),
      titleMedium: Polices.titre(15, poids: FontWeight.w600),
    ),
    dividerTheme: const DividerThemeData(color: Couleurs.bordure, thickness: 1, space: 1),
    cardTheme: CardThemeData(
      color: Couleurs.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Mesures.rayonCarte),
        side: const BorderSide(color: Couleurs.bordure),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Couleurs.primaire,
        minimumSize: tailleBouton,
        shape: formeBouton,
        textStyle: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Couleurs.texte,
        minimumSize: tailleBouton,
        shape: formeBouton,
        side: const BorderSide(color: Couleurs.bordure),
        textStyle: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: tailleBouton, shape: formeBouton),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Couleurs.surface,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Mesures.rayonBouton),
        borderSide: const BorderSide(color: Couleurs.bordure),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Mesures.rayonBouton),
        borderSide: const BorderSide(color: Couleurs.bordure),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Mesures.rayonBouton),
        borderSide: const BorderSide(color: Couleurs.primaire, width: 1.5),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
