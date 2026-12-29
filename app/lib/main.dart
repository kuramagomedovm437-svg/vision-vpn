import 'package:flutter/material.dart';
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
  await RustLib.init();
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
