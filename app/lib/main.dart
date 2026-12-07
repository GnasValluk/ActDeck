import 'package:flutter/material.dart';

import 'src/app.dart';
import 'src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await RustLib.init();
  } catch (error) {
    runApp(_BootErrorApp(error: '$error'));
    return;
  }
  runApp(const ActDeckApp());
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
                    size: 42,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Không tải được Rust core',
                    style: TextStyle(
                      color: Color(0xFFE7EDF7),
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Chạy `flutter run -d windows` từ thư mục app để build native library. '
                    'Nếu vừa build, hãy thử lại.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF8FA0B8), fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  SelectableText(
                    error,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFFCA5A5),
                      fontSize: 11,
                      fontFamily: 'Consolas',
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
