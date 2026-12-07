import 'package:flutter/material.dart';

import 'theme.dart';
import 'ui/home_page.dart';

class ActDeckApp extends StatelessWidget {
  const ActDeckApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ActDeck',
      debugShowCheckedModeBanner: false,
      theme: ActDeckTheme.dark(),
      home: const HomePage(),
    );
  }
}
