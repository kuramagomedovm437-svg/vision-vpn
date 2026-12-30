import 'dart:io';

import 'package:flutter/material.dart';
// ignore: implementation_imports
import 'package:flutter_rust_bridge/src/platform_types/_io.dart' show ExternalLibrary;
import 'package:provider/provider.dart';

import 'src/rust/api.dart' show initApp;
import 'src/rust/frb_generated.dart';
import 'state/vpn_controller.dart';
import 'theme/vision_theme_controller.dart';
import 'ui/root_shell.dart';
import 'ui/widgets/glass.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    // On iOS the Rust static library is linked straight into the Runner
    // executable (no libvpn_ffi.dylib / framework bundle), so symbols must be
    // resolved from the current process instead of the default dylib loader.
    await RustLib.init(
      externalLibrary: Platform.isIOS
          ? ExternalLibrary.process(iKnowHowToUseIt: true)
          : null,
    );
    await initApp();
    final theme = VisionThemeController();
    await theme.load();
    runApp(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => VpnController()),
          ChangeNotifierProvider.value(value: theme),
        ],
        child: const VisionApp(),
      ),
    );
  } catch (error, stack) {
    debugPrint('Vision startup failed: $error\n$stack');
    runApp(_StartupErrorApp(message: error.toString()));
  }
}

class _StartupErrorApp extends StatelessWidget {
  const _StartupErrorApp({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF10071C),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, color: Color(0xFFE9D5FF), size: 48),
                  const SizedBox(height: 16),
                  const Text(
                    'Не удалось запустить Vision',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFB9A8CC), fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class VisionApp extends StatelessWidget {
  const VisionApp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<VisionThemeController>();
    return MaterialApp(
      title: 'Vision client',
      debugShowCheckedModeBanner: false,
      theme: theme.lightTheme,
      darkTheme: theme.darkTheme,
      themeMode: theme.mode,
      builder: (context, child) {
        final colors = Theme.of(context).extension<VisionColors>();
        return Stack(
          children: [
            if (colors?.glass ?? false) const GlassBackdrop(),
            if (theme.id == VisionThemeId.amber) const _AmberBackdrop(),
            Positioned.fill(child: child ?? const SizedBox.shrink()),
          ],
        );
      },
      home: const RootShell(),
    );
  }
}

/// Warm ambient light behind the "Янтарь" theme. Panels stay opaque, the
/// backdrop only adds depth so it reads differently from the flat themes.
class _AmberBackdrop extends StatelessWidget {
  const _AmberBackdrop();

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1C120B), Color(0xFF0B0705)],
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                top: -140,
                right: -110,
                child: Container(
                  width: 380,
                  height: 380,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [Color(0x33FFB45C), Color(0x00FFB45C)],
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: -160,
                left: -130,
                child: Container(
                  width: 420,
                  height: 420,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [Color(0x26FF7E5F), Color(0x00FF7E5F)],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
