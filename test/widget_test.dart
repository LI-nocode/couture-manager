import 'package:couture_manager/data.dart';
import 'package:couture_manager/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Laisse les requêtes SQLite (vraies E/S) se terminer puis redessine.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    // Avance l'horloge pour terminer les animations de navigation.
    await t.pump(const Duration(milliseconds: 500));
  }
}

Future<void> openShell(WidgetTester t, String id, String name, String role) async {
  S.id = id;
  S.name = name;
  S.role = role;
  // Clé unique : force un nouvel écran à chaque changement de rôle.
  await t.pumpWidget(MaterialApp(key: UniqueKey(), home: const Shell()));
  await settle(t);
}

void main() {
  sqfliteFfiInit();

  setUp(() async {
    await DB.i.init(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath);
    S.clear();
  });
  tearDown(() => DB.i.close());

  testWidgets('connexion : PIN incorrect puis correct', (t) async {
    await t.pumpWidget(const App());
    await settle(t);
    expect(find.text('COUTURE MANAGER'), findsOneWidget);

    await t.enterText(find.byKey(const Key('login-pin')), '0000');
    await t.tap(find.byKey(const Key('login-go')));
    await settle(t);
    expect(find.text('PIN incorrect'), findsOneWidget);

    await t.enterText(find.byKey(const Key('login-pin')), '1234');
    await t.tap(find.byKey(const Key('login-go')));
    await settle(t);
    expect(find.text('Espace investisseur'), findsOneWidget);
    expect(S.role, 'admin');

    await t.tap(find.byTooltip('Déconnexion'));
    await settle(t);
    expect(S.role, '');
    expect(find.byKey(const Key('login-pin')), findsOneWidget);
  });

  testWidgets('gestionnaire : onglets et listes', (t) async {
    await openShell(t, 'manager', 'Gestionnaire', 'manager');
    expect(find.text('Bonjour Gestionnaire'), findsOneWidget);
    for (final tab in ['Clients', 'Commandes', 'Validation', 'Tarifs']) {
      await t.tap(find.text(tab).last);
      await settle(t);
      expect(t.takeException(), isNull, reason: tab);
    }
    expect(find.text('Tarif non défini'), findsWidgets);
  });

  testWidgets('couturier : voit son travail', (t) async {
    S.id = 'manager';
    S.role = 'manager';
    await t.runAsync(() async {
      final c = await DB.i.createClient(name: 'Fatou', measures: {'Tour de taille': '70'});
      final g = (await DB.i.q("SELECT id FROM garments WHERE name='Jupe'")).first['id'] as String;
      await DB.i.setTariff('tailor1', g, 1500);
      await DB.i.createOrder(client: c, garment: g, tailor: 'tailor1', qty: 2, due: '2030-01-01');
    });
    await openShell(t, 'tailor1', 'Couturier A', 'tailor');
    expect(find.text('Fatou • Jupe'), findsOneWidget);

    await t.tap(find.text('Fatou • Jupe'));
    await t.pumpAndSettle();
    expect(find.text('Tour de taille : 70 cm'), findsOneWidget);
  });

  testWidgets('caissière et investisseur : pages sans erreur', (t) async {
    await openShell(t, 'cashier', 'Caissière', 'cashier');
    expect(find.textContaining('Aucun couturier à payer'), findsOneWidget);
    await t.tap(find.text('Caisse'));
    await settle(t);
    expect(find.text('Recette'), findsOneWidget);

    await openShell(t, 'admin', 'Investisseur', 'admin');
    for (final tab in ['Finances', 'Journal', 'Équipe']) {
      await t.tap(find.text(tab).last);
      await settle(t);
      expect(t.takeException(), isNull, reason: tab);
    }
    expect(find.text('Recette'), findsNothing); // consultation uniquement
  });
}
