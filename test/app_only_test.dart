import 'package:carto_meteo_gps/src/app_only.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final label in ['Enregistrer', 'Ma position']) {
    testWidgets('$label grisé : un appui renvoie vers l\'appli', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppOnlyButton(icon: Icons.circle, label: label),
          ),
        ),
      );
      expect(find.byType(AlertDialog), findsNothing);

      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.textContaining('que dans l\'appli Spot'), findsOneWidget);
      expect(find.text('Télécharger l\'appli'), findsOneWidget);

      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  }
}
