import 'package:carto_meteo_gps/src/place_actions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('lieu choisi : boutons Météogramme et Météo 3D', (tester) async {
    final taps = <String>[];
    Future<void> show({VoidCallback? on3d}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlaceButtons(onGram: () => taps.add('gram'), on3d: on3d),
        ),
      ),
    );
    await show(on3d: () => taps.add('3d'));
    await tester.tap(find.text('Météogramme'));
    await tester.tap(find.text('Météo 3D'));
    expect(taps, ['gram', '3d']);
    // Sans 3D possible : le météogramme seul.
    await show();
    expect(find.text('Météogramme'), findsOneWidget);
    expect(find.text('Météo 3D'), findsNothing);
  });
}
