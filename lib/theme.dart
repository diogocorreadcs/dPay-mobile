import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Tema escuro ligado em Configurações. As cores abaixo leem este valor: trocar o tema reconstrói
/// o app inteiro (veja trocarTema em lib/shared/preferencias.dart).
bool temaEscuro = false;

Color _cor(int claro, int escuro) => Color(temaEscuro ? escuro : claro);

// Paleta do dPay desktop (src/renderer/styles.css e skill modelo-interface); a escura segue os mesmos papéis.
Color get corCanvas => _cor(0xFFF6F9F7, 0xFF0E1512);
Color get corSuperficie => _cor(0xFFFFFFFF, 0xFF17211C);
Color get corBorda => _cor(0xFFDCE5DF, 0xFF2B3B33);
Color get corPrimaria => _cor(0xFF156F4B, 0xFF3FAF7E);
Color get corSobrePrimaria => _cor(0xFFFFFFFF, 0xFF06231A);
Color get corVerdeSuave => _cor(0xFFE3F2EB, 0xFF1C3A2C);
Color get corVerdeEscuro => _cor(0xFF0F4C33, 0xFFBDEBD3);
Color get corTexto => _cor(0xFF13221B, 0xFFE4EEE8);
Color get corTextoSecundario => _cor(0xFF4B6156, 0xFF9FB5A9);
Color get corRotulo => _cor(0xFF31483C, 0xFFB8CCC1);
Color get corBotaoSecundario => _cor(0xFF244536, 0xFFD3E6DB);
Color get corPago => _cor(0xFF146B43, 0xFF5CCB93);
Color get corPendente => _cor(0xFF8A5600, 0xFFF0B54A);
Color get corPendenteFundo => _cor(0xFFFEF3C7, 0xFF33270C);
Color get corPendenteBorda => _cor(0xFFF2D99A, 0xFF5C4614);
Color get corErro => _cor(0xFFB91C1C, 0xFFF28B8B);
Color get corErroFundo => _cor(0xFFFEE2E2, 0xFF3A1717);

// Papel e tinta não mudam com o tema: assinaturas e logos são imagens com fundo transparente e
// traço escuro, que também vão para o PDF.
const corPapel = Color(0xFFFFFFFF);
const corTinta = Color(0xFF13221B);

const numerosTabulares = [FontFeature.tabularFigures()];

/// Botão menor (40dp) para ações dentro de itens de lista, como o .button.compact do desktop.
const botaoCompacto = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size(0, 40)),
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
);

final _raio = BorderRadius.circular(6);
final _forma = RoundedRectangleBorder(borderRadius: _raio);
const _alturaToque = Size(0, 48); // 42px no desktop; 48dp é o alvo de toque mínimo no Android

ThemeData? _temaClaro, _temaEscuro;

/// Tema do MaterialApp para o valor atual de [temaEscuro].
ThemeData get dpayTema => temaEscuro ? (_temaEscuro ??= _criarTema()) : (_temaClaro ??= _criarTema());

ThemeData _criarTema() => ThemeData(
  brightness: temaEscuro ? Brightness.dark : Brightness.light,
  colorScheme: ColorScheme(
    brightness: temaEscuro ? Brightness.dark : Brightness.light,
    primary: corPrimaria,
    onPrimary: corSobrePrimaria,
    secondary: corPrimaria,
    onSecondary: corSobrePrimaria,
    secondaryContainer: corVerdeSuave,
    onSecondaryContainer: corVerdeEscuro,
    surface: corSuperficie,
    onSurface: corTexto,
    onSurfaceVariant: corTextoSecundario,
    outline: corBorda,
    outlineVariant: corBorda,
    error: corErro,
    onError: corSuperficie,
    errorContainer: corErroFundo,
    onErrorContainer: corErro,
  ),
  scaffoldBackgroundColor: corCanvas,
  appBarTheme: AppBarTheme(
    backgroundColor: corCanvas,
    foregroundColor: corTexto,
    elevation: 0,
    scrolledUnderElevation: 0,
  ),
  dividerTheme: DividerThemeData(color: corBorda, space: 1, thickness: 1),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: corSuperficie,
    floatingLabelBehavior: FloatingLabelBehavior.always, // rótulo sempre visível, como no desktop
    labelStyle: TextStyle(color: corRotulo, fontWeight: FontWeight.w600),
    border: OutlineInputBorder(
      borderRadius: _raio,
      borderSide: BorderSide(color: corBorda),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: _raio,
      borderSide: BorderSide(color: corBorda),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: _raio,
      borderSide: BorderSide(color: corPrimaria, width: 2),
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
      backgroundColor: corSuperficie,
      side: BorderSide(color: corBorda),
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
      backgroundColor: corSuperficie,
      selectedBackgroundColor: corVerdeSuave,
      selectedForegroundColor: corVerdeEscuro,
      side: BorderSide(color: corBorda),
      shape: _forma,
    ),
  ),
  floatingActionButtonTheme: FloatingActionButtonThemeData(
    backgroundColor: corPrimaria,
    foregroundColor: corSobrePrimaria,
    elevation: 1,
    highlightElevation: 2,
    shape: _forma,
  ),
  navigationBarTheme: NavigationBarThemeData(
    backgroundColor: corSuperficie,
    indicatorColor: corVerdeSuave,
    surfaceTintColor: Colors.transparent,
  ),
  dialogTheme: DialogThemeData(
    backgroundColor: corSuperficie,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
  ),
  snackBarTheme: SnackBarThemeData(
    backgroundColor: corTexto,
    contentTextStyle: TextStyle(color: corCanvas),
    behavior: SnackBarBehavior.floating,
  ),
);

/// Ícones da barra de status claros no tema escuro e escuros no claro.
SystemUiOverlayStyle get estiloBarraSistema => temaEscuro ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;
