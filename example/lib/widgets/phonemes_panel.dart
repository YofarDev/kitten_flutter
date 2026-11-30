import 'package:material_ui/material_ui.dart';

import '../demo_controller.dart';

/// IPA of the text, editable, with a button to speak it.
class PhonemesPanel extends StatelessWidget {
  const PhonemesPanel({super.key, required this.controller});

  final DemoController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Phonemes (IPA)', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        TextField(
          key: const Key('phonemes'),
          controller: c.phonemesController,
          maxLines: 3,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: 'Press "Show phonemes", edit, then "Speak phonemes"',
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: c.busy ? null : c.showPhonemes,
              icon: const Icon(Icons.abc),
              label: const Text('Show phonemes'),
            ),
            OutlinedButton.icon(
              onPressed: c.busy ? null : c.speakPhonemes,
              icon: const Icon(Icons.record_voice_over),
              label: const Text('Speak phonemes'),
            ),
          ],
        ),
      ],
    );
  }
}
