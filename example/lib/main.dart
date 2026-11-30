import 'package:material_ui/material_ui.dart';

import 'demo_page.dart';

void main() {
  runApp(const KittenDemoApp());
}

class KittenDemoApp extends StatelessWidget {
  const KittenDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KittenTTS Demo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.orange, useMaterial3: true),
      home: const DemoPage(),
    );
  }
}
