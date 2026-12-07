import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'src/app.dart';
import 'src/output/output_protocol.dart';
import 'src/output/output_window.dart';
import 'src/rust/frb_generated.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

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
  runApp(ActDeckApp(openOutput: args.contains('--output')));
}

class _BootErrorApp extends StatelessWidget {
  const _BootErrorApp({required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF080D18),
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
                    color: Color(0xFFEF4444),
                    size: 46,
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Không khởi động được Rust core',
                    style: TextStyle(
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
                      color: Color(0xFF94A3B8),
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
