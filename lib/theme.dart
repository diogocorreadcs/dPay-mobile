import 'package:material_ui/material_ui.dart';

// Paleta do dPay desktop (src/renderer/styles.css e skill modelo-interface).
const corCanvas = Color(0xFFF6F9F7);
const corBorda = Color(0xFFDCE5DF);
const corPrimaria = Color(0xFF156F4B);
const corVerdeSuave = Color(0xFFE3F2EB);
const corVerdeEscuro = Color(0xFF0F4C33);
const corTexto = Color(0xFF13221B);
const corTextoSecundario = Color(0xFF4B6156);
const corBotaoSecundario = Color(0xFF244536);
const corPago = Color(0xFF146B43);
const corPendente = Color(0xFF8A5600);
const corPendenteFundo = Color(0xFFFEF3C7);
const corErro = Color(0xFFB91C1C);
const corErroFundo = Color(0xFFFEE2E2);

const numerosTabulares = [FontFeature.tabularFigures()];

/// Botão menor (40dp) para ações dentro de itens de lista, como o .button.compact do desktop.
const botaoCompacto = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size(0, 40)),
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
);

final _raio = BorderRadius.circular(6);
final _forma = RoundedRectangleBorder(borderRadius: _raio);
const _alturaToque = Size(0, 48); // 42px no desktop; 48dp é o alvo de toque mínimo no Android

final dpayTema = ThemeData(
  colorScheme: const ColorScheme.light(
    primary: corPrimaria,
    onPrimary: Colors.white,
    secondary: corPrimaria,
    onSecondary: Colors.white,
    secondaryContainer: corVerdeSuave,
    onSecondaryContainer: corVerdeEscuro,
    surface: Colors.white,
    onSurface: corTexto,
    onSurfaceVariant: corTextoSecundario,
    outline: corBorda,
    outlineVariant: corBorda,
    error: corErro,
    errorContainer: corErroFundo,
    onErrorContainer: corErro,
  ),
  scaffoldBackgroundColor: corCanvas,
  appBarTheme: const AppBarTheme(
    backgroundColor: corCanvas,
    foregroundColor: corTexto,
    elevation: 0,
    scrolledUnderElevation: 0,
  ),
  dividerTheme: const DividerThemeData(color: corBorda, space: 1, thickness: 1),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: Colors.white,
    floatingLabelBehavior: FloatingLabelBehavior.always, // rótulo sempre visível, como no desktop
    labelStyle: const TextStyle(color: Color(0xFF31483C), fontWeight: FontWeight.w600),
    border: OutlineInputBorder(
      borderRadius: _raio,
      borderSide: const BorderSide(color: corBorda),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: _raio,
      borderSide: const BorderSide(color: corBorda),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: _raio,
      borderSide: const BorderSide(color: corPrimaria, width: 2),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: _alturaToque,
      shape: _forma,
      textStyle: const TextStyle(fontWeight: FontWeight.w600),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      minimumSize: _alturaToque,
      shape: _forma,
      foregroundColor: corBotaoSecundario,
      backgroundColor: Colors.white,
      side: const BorderSide(color: corBorda),
      textStyle: const TextStyle(fontWeight: FontWeight.w600),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      minimumSize: _alturaToque,
      shape: _forma,
      textStyle: const TextStyle(fontWeight: FontWeight.w600),
    ),
  ),
  segmentedButtonTheme: SegmentedButtonThemeData(
    style: SegmentedButton.styleFrom(
      backgroundColor: Colors.white,
      selectedBackgroundColor: corVerdeSuave,
      selectedForegroundColor: corVerdeEscuro,
      side: const BorderSide(color: corBorda),
      shape: _forma,
    ),
  ),
  floatingActionButtonTheme: FloatingActionButtonThemeData(
    backgroundColor: corPrimaria,
    foregroundColor: Colors.white,
    elevation: 1,
    highlightElevation: 2,
    shape: _forma,
  ),
  navigationBarTheme: const NavigationBarThemeData(
    backgroundColor: Colors.white,
    indicatorColor: corVerdeSuave,
    surfaceTintColor: Colors.transparent,
  ),
  dialogTheme: DialogThemeData(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
  ),
  snackBarTheme: const SnackBarThemeData(backgroundColor: corTexto, behavior: SnackBarBehavior.floating),
);
