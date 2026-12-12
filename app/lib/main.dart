import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

import 'src/app.dart';
import 'src/i18n/app_locale.dart';
import 'src/i18n/i18n.dart';
import 'src/output/output_protocol.dart';
import 'src/output/output_window.dart';
import 'src/rust/frb_generated.dart';
import 'src/theme.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await AppLocale.instance.load();

  // desktop_multi_window starts the child engine with
  // ["multi_window", windowId, windowArgument].
  if (args.length >= 3 && args.first == 'multi_window') {
    final outputArguments = OutputWindowArguments.tryParse(args[2]);
    if (outputArguments != null) {
      await runOutputWindow(arguments: outputArguments);
      return;
    }
  }

  try {
    await RustLib.init();
  } catch (error) {
    runApp(_BootErrorApp(error: '$error'));
    return;
  }
  await _configureMainWindow();
  runApp(ActDeckApp(openOutput: args.contains('--output')));
}

/// Keep the operator window above the size where the console layout breaks.
Future<void> _configureMainWindow() async {
  try {
    await windowManager.ensureInitialized();
    await windowManager.setMinimumSize(const Size(1024, 620));
    await windowManager.setTitle('ActDeck');
  } catch (error) {
    debugPrint('ActDeck: could not configure the window: $error');
  }
}

class _BootErrorApp extends StatelessWidget {
  const _BootErrorApp({required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: ActDeckTheme.background,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: ActDeckTheme.red,
                    size: 46,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    tr(
                      'Không khởi động được Rust core',
                      'Could not start the Rust core',
                    ),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    error,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: ActDeckTheme.muted,
                      fontSize: 13,
                      height: 1.5,
                    ),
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
