import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_flutter_example/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('shows nano French defaults and swaps model and language', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    await tester.pumpWidget(const KittenDemoApp());

    // nano int8 and French are selected, with the French nano voices.
    final french = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Français'),
    );
    expect(french.selected, isTrue);
    for (final voice in ['Juliette', 'Gabriel', 'Nicolas']) {
      expect(find.widgetWithText(ChoiceChip, voice), findsOneWidget);
    }
    expect(find.textContaining('Bonjour, comment allez-vous'), findsOneWidget);
    expect(find.textContaining('Download for fr'), findsOneWidget);

    // Switching language swaps the sample text and the voice chips.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Deutsch'));
    await tester.pump();
    expect(find.textContaining('Hallo, dies ist ein Test'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Anna'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Juliette'), findsNothing);

    // mini adds languages, among them Japanese marked "phoneme input".
    expect(find.textContaining('phoneme input'), findsNothing);
    await tester.tap(find.text('mini'));
    await tester.pump();
    expect(find.textContaining('日本語 (phoneme input)'), findsOneWidget);
    expect(find.textContaining('One multilingual model'), findsOneWidget);
  });
}
