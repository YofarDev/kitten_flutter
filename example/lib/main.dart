// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:audioplayers/audioplayers.dart' show PlayerState;
import 'package:flutter/material.dart';
import 'package:kitten_tts_flutter/kitten_tts_flutter.dart';
import 'package:logger/logger.dart';

final Logger _log = Logger(printer: SimplePrinter());

void main() {
  runApp(const MyApp());
}

/// French sample sentences (default language of the demo).
const String _frenchSamples =
    'Bonjour, comment allez-vous aujourd\'hui ?\n'
    'Il y a 18,5 degrés dehors, et le soleil se couche sur la ville.\n'
    'Les petits chats dorment tranquillement près de la fenêtre.';

String _sampleFor(String language) =>
    language == 'fr' ? _frenchSamples : TTSTestStrings.forLanguage(language);

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KittenTTS Demo',
      theme: ThemeData(colorSchemeSeed: Colors.orange, useMaterial3: true),
      home: const DemoPage(),
    );
  }
}

class DemoPage extends StatefulWidget {
  const DemoPage({super.key});

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  final KittenTTS _tts = KittenTTS();
  final TTSAudioPlayer _player = TTSAudioPlayer();
  final TextEditingController _textController = TextEditingController(
    text: _frenchSamples,
  );
  StreamSubscription<PlayerState>? _playerSub;

  String _language = 'fr';
  String _voice = TTSVoice.defaultFor('fr')!.key;
  double _speed = 1.0;
  bool _busy = false;
  bool _playing = false;
  String _status = 'Pick a language and press Synthesize.';
  double? _progress;
  String? _errorMessage;
  String? _timing;

  @override
  void initState() {
    super.initState();
    _playerSub = _player.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() => _playing = state == PlayerState.playing);
    });
  }

  @override
  void dispose() {
    _playerSub?.cancel();
    _textController.dispose();
    _player.dispose();
    _tts.dispose();
    super.dispose();
  }

  void _selectLanguage(String code) {
    setState(() {
      _language = code;
      _voice = TTSVoice.defaultFor(code)!.key;
      _textController.text = _sampleFor(code);
      _timing = null;
      _errorMessage = null;
    });
  }

  Future<void> _loadLanguage(String code) async {
    if (_tts.loadedLanguages.contains(code)) return;
    setState(() {
      _status = 'Checking model files...';
      _progress = null;
    });
    await _tts.initialize(
      language: code,
      onProgress: (completed, total, file, fileProgress) {
        if (!mounted) return;
        setState(() {
          _progress = fileProgress;
          _status =
              'Downloading (${completed.clamp(0, total)}/$total) '
              '$file ${(fileProgress * 100).round()}%';
        });
      },
    );
    if (mounted) setState(() => _status = 'Speech engine ready.');
  }

  Future<void> _synthesize() async {
    final text = _textController.text.trim();
    if (text.isEmpty || _busy) return;
    final language = _language;
    setState(() {
      _busy = true;
      _errorMessage = null;
      _timing = null;
    });
    try {
      await _loadLanguage(language);
      if (mounted) {
        setState(() {
          _status = 'Synthesizing...';
          _progress = null;
        });
      }
      final watch = Stopwatch()..start();
      final result = await _tts.synthesize(
        text,
        language: language,
        voice: _voice,
        config: TTSConfig(speed: _speed),
      );
      watch.stop();
      _log.i(
        'Synthesized ${result.duration.toStringAsFixed(2)}s of audio '
        'in ${watch.elapsedMilliseconds} ms',
      );
      if (mounted) {
        setState(() {
          _timing =
              'Synthesis: ${watch.elapsedMilliseconds} ms - '
              'audio: ${result.duration.toStringAsFixed(2)} s';
          _status = 'Playing...';
        });
      }
      await _player.play(result);
    } catch (e, stack) {
      _log.e('Synthesis failed', error: e, stackTrace: stack);
      if (mounted) setState(() => _errorMessage = 'TTS error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
          if (_errorMessage == null) _status = 'Done.';
        });
      }
    }
  }

  Future<void> _stop() => _player.stop();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = theme.textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(
        title: const Text('KittenTTS Demo'),
        backgroundColor: theme.colorScheme.inversePrimary,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _playing ? _stop : (_busy ? null : _synthesize),
        icon: Icon(_playing ? Icons.stop : Icons.play_arrow),
        label: Text(_playing ? 'Stop' : 'Synthesize'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Language', style: heading),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final lang in TTSLanguage.all)
                    ChoiceChip(
                      label: Text(lang.nativeName),
                      selected: lang.code == _language,
                      onSelected: _busy
                          ? null
                          : (_) => _selectLanguage(lang.code),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              Text('Voice', style: heading),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final voice in TTSVoice.forLanguage(_language))
                    ChoiceChip(
                      avatar: Icon(
                        voice.gender == TTSVoiceGender.female
                            ? Icons.female
                            : Icons.male,
                        size: 18,
                      ),
                      label: Text(voice.name),
                      selected: voice.key == _voice,
                      onSelected: (_) => setState(() => _voice = voice.key),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              Text('Speed: ${_speed.toStringAsFixed(2)}x', style: heading),
              Slider(
                value: _speed,
                min: 0.5,
                max: 2.0,
                divisions: 30,
                label: _speed.toStringAsFixed(2),
                onChanged: (v) => setState(() => _speed = v),
              ),
              const SizedBox(height: 16),
              Text('Text to speak', style: heading),
              const SizedBox(height: 8),
              TextField(
                controller: _textController,
                maxLines: 6,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  hintText: 'Enter text here...',
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.refresh),
                    tooltip: 'Reset to the sample text',
                    onPressed: () => setState(
                      () => _textController.text = _sampleFor(_language),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (_busy) LinearProgressIndicator(value: _progress),
              const SizedBox(height: 8),
              Text(_status, key: const Key('status')),
              if (_timing != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_timing!, key: const Key('timing')),
                ),
              if (_errorMessage != null)
                Card(
                  color: theme.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(_errorMessage!),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
