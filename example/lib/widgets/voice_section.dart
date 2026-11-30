import 'package:kitten_flutter/kitten_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../demo_controller.dart';

IconData _genderIcon(TTSVoiceGender g) => switch (g) {
      TTSVoiceGender.female => Icons.female,
      TTSVoiceGender.male => Icons.male,
      TTSVoiceGender.unknown => Icons.record_voice_over,
    };

/// Voice chips and the optional two-voice mix.
class VoiceSection extends StatelessWidget {
  const VoiceSection({super.key, required this.controller});

  final DemoController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final heading = Theme.of(context).textTheme.titleMedium;
    final voices = c.voices;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Voice', style: heading),
            const Spacer(),
            const Text('Mix'),
            Switch(
              key: const Key('mix'),
              value: c.mix,
              onChanged: c.setMix,
            ),
          ],
        ),
        _Chips(voices: voices, selected: c.voice, onSelected: c.selectVoice),
        if (c.mix) ...[
          const SizedBox(height: 12),
          Text('Second voice', style: heading),
          const SizedBox(height: 8),
          _Chips(
            voices: voices,
            selected: c.voice2,
            onSelected: c.selectVoice2,
          ),
          Row(
            children: [
              Text('${((1 - c.mixRatio) * 100).round()}%'),
              Expanded(
                child: Slider(
                  value: c.mixRatio,
                  divisions: 20,
                  label: '${(c.mixRatio * 100).round()}% second voice',
                  onChanged: c.setMixRatio,
                ),
              ),
              Text('${(c.mixRatio * 100).round()}%'),
            ],
          ),
        ],
      ],
    );
  }
}

class _Chips extends StatelessWidget {
  const _Chips({
    required this.voices,
    required this.selected,
    required this.onSelected,
  });

  final List<TTSVoice> voices;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final v in voices)
            Tooltip(
              message: v.description,
              child: ChoiceChip(
                avatar: Icon(_genderIcon(v.gender), size: 18),
                label: Text(v.name),
                selected: v.key == selected,
                onSelected: (_) => onSelected(v.key),
              ),
            ),
        ],
      ),
    );
  }
}
