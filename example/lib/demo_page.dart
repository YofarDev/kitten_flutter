import 'package:material_ui/material_ui.dart';

import 'demo_controller.dart';
import 'widgets/actions_panel.dart';
import 'widgets/model_section.dart';
import 'widgets/phonemes_panel.dart';
import 'widgets/settings_section.dart';
import 'widgets/voice_section.dart';

class DemoPage extends StatefulWidget {
  const DemoPage({super.key});

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  final DemoController _c = DemoController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('KittenTTS Demo'),
          backgroundColor: theme.colorScheme.inversePrimary,
        ),
        floatingActionButton: FloatingActionButton.extended(
          key: const Key('speak'),
          onPressed: _c.playing ? _c.stop : (_c.busy ? null : _c.speak),
          icon: Icon(_c.playing ? Icons.stop : Icons.play_arrow),
          label: Text(_c.playing ? 'Stop' : 'Speak'),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 140),
                children: [
                  ModelSection(controller: _c),
                  const SizedBox(height: 16),
                  VoiceSection(controller: _c),
                  const SizedBox(height: 16),
                  SettingsSection(controller: _c),
                  const SizedBox(height: 16),
                  Text('Text to speak', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('text'),
                    controller: _c.textController,
                    maxLines: 5,
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      hintText: 'Enter text here...',
                      helperText: _c.textSupported
                          ? null
                          : 'Japanese has no text phonemizer here: Speak '
                              'uses the phoneme field below.',
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.refresh),
                        tooltip: 'Reset to the sample text',
                        onPressed: _c.resetText,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  PhonemesPanel(controller: _c),
                  const SizedBox(height: 16),
                  ActionsPanel(controller: _c),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
