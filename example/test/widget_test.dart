// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_tts_flutter_example/main.dart';

void main() {
  testWidgets('shows French defaults and swaps samples per language', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp());

    // French is selected by default, with its three voices.
    final french = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Français'),
    );
    expect(french.selected, isTrue);
    for (final voice in ['Juliette', 'Gabriel', 'Nicolas']) {
      expect(find.widgetWithText(ChoiceChip, voice), findsOneWidget);
    }
    expect(find.textContaining('Bonjour, comment allez-vous'), findsOneWidget);
    expect(find.text('Synthesize'), findsOneWidget);

    // Switching language swaps the sample text and the voice chips.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Deutsch'));
    await tester.pump();
    expect(find.textContaining('Hallo, dies ist ein Test'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Anna'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Juliette'), findsNothing);
  });
}
