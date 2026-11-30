import 'package:kitten_flutter/kitten_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../demo_controller.dart';

/// Model size and precision pickers, language chips.
class ModelSection extends StatelessWidget {
  const ModelSection({super.key, required this.controller});

  final DemoController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final heading = Theme.of(context).textTheme.titleMedium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Model', style: heading),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<TTSModelSize>(
              key: const Key('size'),
              showSelectedIcon: false,
              segments: [
                for (final s in TTSModelSize.values)
                  ButtonSegment(value: s, label: Text(s.name)),
              ],
              selected: {c.model.size},
              onSelectionChanged: c.busy
                  ? null
                  : (s) => c.selectModel(TTSModel(s.first, c.model.precision)),
            ),
            SegmentedButton<TTSPrecision>(
              key: const Key('precision'),
              showSelectedIcon: false,
              segments: [
                for (final p in TTSPrecision.values)
                  ButtonSegment(value: p, label: Text(p.name)),
              ],
              selected: {c.model.precision},
              onSelectionChanged: c.busy
                  ? null
                  : (p) => c.selectModel(TTSModel(c.model.size, p.first)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '${c.model.isMultilingual ? 'One multilingual model. ' : ''}'
          'Download for ${c.language}: ${c.languageMb.toStringAsFixed(1)} MB '
          '(${c.model.phonemizerVersion} phonemizer, '
          '${c.model.languages.length} languages)',
          key: const Key('download-size'),
        ),
        const SizedBox(height: 16),
        Text('Language', style: heading),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final lang in c.model.languages)
              ChoiceChip(
                avatar: c.downloaded.contains(lang.code)
                    ? const Icon(Icons.check_circle, size: 18)
                    : null,
                label: Text(
                  c.model.supportsText(lang.code)
                      ? lang.nativeName
                      : '${lang.nativeName} (phoneme input)',
                ),
                tooltip: c.downloaded.contains(lang.code)
                    ? '${lang.name}: downloaded'
                    : '${lang.name}: '
                        '${(c.model.downloadBytes(lang.code) / 1e6).toStringAsFixed(1)} MB',
                selected: lang.code == c.language,
                onSelected: c.busy ? null : (_) => c.selectLanguage(lang.code),
              ),
          ],
        ),
      ],
    );
  }
}
