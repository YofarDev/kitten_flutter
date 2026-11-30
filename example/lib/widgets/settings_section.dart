import 'package:kitten_flutter/kitten_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../demo_controller.dart';

String _providerName(OrtProvider? p) => p == null ? 'CPU (default)' : p.name;

/// Speed and gap sliders plus the "Advanced" expansion.
class SettingsSection extends StatelessWidget {
  const SettingsSection({super.key, required this.controller});

  final DemoController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LabeledSlider(
          label: 'Speed ${c.speed.toStringAsFixed(2)}x',
          value: c.speed,
          min: 0.5,
          max: 2.0,
          divisions: 30,
          onChanged: c.setSpeed,
        ),
        _LabeledSlider(
          label: 'Gap between chunks ${c.gap.toStringAsFixed(2)} s',
          value: c.gap,
          min: 0,
          max: 1,
          divisions: 20,
          onChanged: c.setGap,
        ),
        Card(
          margin: EdgeInsets.zero,
          child: ExpansionTile(
            key: const Key('advanced'),
            title: const Text('Advanced'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _LabeledSlider(
                label: 'Fade ${c.fadeMs.round()} ms',
                value: c.fadeMs,
                min: 0,
                max: 50,
                divisions: 50,
                onChanged: c.setFadeMs,
              ),
              _LabeledSlider(
                label: 'Max phonemes per chunk ${c.maxPhonemes.round()}',
                value: c.maxPhonemes,
                min: 50,
                max: 500,
                divisions: 45,
                onChanged: c.setMaxPhonemes,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Trim silence'),
                value: c.trimSilence,
                onChanged: c.setTrim,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Streaming playback'),
                subtitle: const Text('Plays each chunk as soon as it is ready'),
                value: c.streaming,
                onChanged: c.setStreaming,
              ),
              const Divider(),
              Text('ONNX Runtime (recreates the engine)',
                  style: Theme.of(context).textTheme.labelLarge),
              _LabeledSlider(
                label: c.threads == 0
                    ? 'Threads: auto'
                    : 'Threads: ${c.threads}',
                value: c.threads.toDouble(),
                min: 0,
                max: 8,
                divisions: 8,
                onChanged: c.busy ? null : (v) => c.setThreads(v.round()),
              ),
              Row(
                children: [
                  const Text('Provider'),
                  const SizedBox(width: 16),
                  DropdownButton<OrtProvider?>(
                    key: const Key('provider'),
                    value: c.provider,
                    items: [
                      for (final p in c.providerChoices)
                        DropdownMenuItem(
                          value: p,
                          child: Text(_providerName(p)),
                        ),
                    ],
                    onChanged: c.busy ? null : c.setProvider,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(label),
        ),
        Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
