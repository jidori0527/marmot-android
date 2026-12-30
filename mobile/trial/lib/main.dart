// Yamabiko Android client — application entry point.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'design.dart';
import 'glass.dart';
import 'pages/nodes_page.dart';
import 'pages/run_page.dart';
import 'pages/settings_page.dart';
import 'pages/traffic_page.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Start from the last session's preferences so the first frame already has
  // the right palette and theme (AppState.load() runs before the UI appears).
  final sp = await SharedPreferences.getInstance();
  AppState.instance.themeMode = sp.getString('theme') ?? 'auto';
  AppState.instance.palette = sp.getString('palette') ?? 'nozomi';
  await Design.instance.load();
  runApp(const YamabikoApp());
  AppState.instance.load();
}

class YamabikoApp extends StatefulWidget {
  const YamabikoApp({super.key});

  @override
  State<YamabikoApp> createState() => _YamabikoAppState();
}

class _YamabikoAppState extends State<YamabikoApp> with WidgetsBindingObserver {
  late String _themeMode = AppState.instance.themeMode;
  late String _palette = AppState.instance.palette;
  ThemeData? _light;
  ThemeData? _dark;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppState.instance.addListener(_onAppState);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppState.instance.removeListener(_onAppState);
    super.dispose();
  }

  // The screen going off (or the app leaving the screen) lets the polling
  // timer rest between samples; the tunnel itself is a foreground service
  // and does not depend on it.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    AppState.instance.setForeground(state == AppLifecycleState.resumed);
  }

  // Only a change of theme or palette rebuilds MaterialApp. AppState ticks
  // twice a second while connected; rebuilding the whole app for every tick
  // was what made the screens stutter.
  void _onAppState() {
    final s = AppState.instance;
    if (s.themeMode == _themeMode && s.palette == _palette) return;
    setState(() {
      _themeMode = s.themeMode;
      _palette = s.palette;
      _light = null;
      _dark = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    YamabikoColors.usePalette(_palette);
    final light = _light ??= _theme(Brightness.light);
    final dark = _dark ??= _theme(Brightness.dark);
    final mode = switch (_themeMode) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    return ListenableBuilder(
      listenable: Design.instance,
      builder: (context, _) => MaterialApp(
        title: 'Yamabiko',
        debugShowCheckedModeBanner: false,
        theme: light,
        darkTheme: dark,
        themeMode: mode,
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        // 设计参数 → 字号: one textScaler for every text in the app.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(Design.instance.tokens.typeSize),
          ),
          child: child!,
        ),
        home: const MainShell(),
      ),
    );
  }
}

ThemeData _theme(Brightness b) {
  final dark = b == Brightness.dark;
  final base = ThemeData(
    useMaterial3: true,
    colorSchemeSeed: YamabikoColors.green,
    brightness: b,
    scaffoldBackgroundColor: dark
        ? YamabikoColors.fieldDark
        : YamabikoColors.field,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: const AppBarTheme(elevation: 0, scrolledUnderElevation: 0),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
  // Tabular figures: every number in the app lines up column-wise.
  TextStyle? tnum(TextStyle? s) =>
      s?.copyWith(fontFeatures: const [ui.FontFeature.tabularFigures()]);
  final t = base.textTheme;
  return base.copyWith(
    textTheme: t.copyWith(
      displayLarge: tnum(t.displayLarge),
      displayMedium: tnum(t.displayMedium),
      displaySmall: tnum(t.displaySmall),
      headlineLarge: tnum(t.headlineLarge),
      headlineMedium: tnum(t.headlineMedium),
      headlineSmall: tnum(t.headlineSmall),
      titleLarge: tnum(t.titleLarge),
      titleMedium: tnum(t.titleMedium),
      titleSmall: tnum(t.titleSmall),
      bodyLarge: tnum(t.bodyLarge),
      bodyMedium: tnum(t.bodyMedium),
      bodySmall: tnum(t.bodySmall),
      labelLarge: tnum(t.labelLarge),
      labelMedium: tnum(t.labelMedium),
      labelSmall: tnum(t.labelSmall),
    ),
    // The nav bar's selected icon sits on `greenSoft` (a light tint in every
    // palette): the M3 defaults pick a light on-secondary-container colour in
    // the dark theme and the icon vanishes. The accent itself reads on the
    // tint in both themes; unselected icons use the muted grey.
    navigationBarTheme: NavigationBarThemeData(
      indicatorColor: YamabikoColors.greenSoft,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? YamabikoColors.green
              : (dark ? YamabikoColors.mutedDark : YamabikoColors.mutedLight),
        ),
      ),
    ),
  );
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  // The pages of the IndexedStack all stay alive; TickerMode tells the
  // hidden ones they are off stage. LiveBuilder reads it, so a stats tick
  // rebuilds only the page on screen.
  static const List<Widget> _tabs = [
    ContentWidth(child: RunPage()),
    ContentWidth(child: TrafficPage()),
    ContentWidth(child: NodesPage()),
    ContentWidth(child: SettingsPage()),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      backgroundColor: Colors.transparent,
      body: LiquidBackdrop(
        child: IndexedStack(
          index: _index,
          children: [
            for (var i = 0; i < _tabs.length; i++)
              TickerMode(enabled: i == _index, child: _tabs[i]),
          ],
        ),
      ),
      bottomNavigationBar: GlassTabBar(
        index: _index,
        onSelect: (i) {
          HapticFeedback.selectionClick();
          setState(() => _index = i);
        },
        items: const [
          GlassTabItem(
            icon: Icons.grid_view_rounded,
            selectedIcon: Icons.grid_view_rounded,
            label: '仪表盘',
          ),
          GlassTabItem(
            icon: Icons.show_chart,
            selectedIcon: Icons.show_chart,
            label: '流量',
          ),
          GlassTabItem(
            icon: Icons.public,
            selectedIcon: Icons.public,
            label: '代理',
          ),
          GlassTabItem(
            icon: Icons.settings_outlined,
            selectedIcon: Icons.settings,
            label: '设置',
          ),
        ],
      ),
    );
  }
}
