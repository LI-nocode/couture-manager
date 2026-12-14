import 'package:couture_manager/data.dart';
import 'package:couture_manager/main.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

late FakeFirebaseFirestore fs;

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> openShell(WidgetTester t, String id, String name, String role) async {
  S.id = id;
  S.name = name;
  S.role = role;
  S.login = id;
  await t.pumpWidget(App(key: UniqueKey(), home: const Shell()));
  await settle(t);
}

void main() {
  setUp(() async {
    fs = FakeFirebaseFirestore();
    DB.i.fs = fs;
    await fs.collection('users').doc('tailor1').set({'login': 'tailor1', 'name': 'Couturier A', 'role': 'tailor', 'active': true});
    for (final g in defaultGarments) {
      await fs.collection('garments').doc(g).set({'name': g, 'active': true});
    }
  });

  testWidgets('administrateur : onglets, bilan et filtres par date', (t) async {
    await openShell(t, 'admin', 'Awa', 'admin');
    expect(find.text('Awa • Administrateur'), findsOneWidget);
    expect(find.text('Ce mois'), findsOneWidget);
    expect(find.textContaining('Copier le bilan'), findsOneWidget);
    for (final tab in [Icons.assignment, Icons.person, Icons.account_balance_wallet, Icons.history, Icons.people]) {
      await t.tap(find.byIcon(tab).last);
      await settle(t);
      expect(t.takeException(), isNull, reason: '$tab');
    }
    expect(find.text('Couturier A'), findsOneWidget);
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

  testWidgets('couturier : voit son travail et les mesures utiles', (t) async {
    S.id = 'manager';
    S.role = 'manager';
    await t.runAsync(() async {
      final c = await DB.i.createClient(name: 'Fatou', measures: {'Tour de taille': '70', 'Dos': '40'});
      await DB.i.setTariff('tailor1', 'Jupe', 1500);
      await DB.i.createOrder(client: c, garment: 'Jupe', tailor: 'tailor1', qty: 2, due: '2030-01-01');
    });
    await openShell(t, 'tailor1', 'Couturier A', 'tailor');
    expect(find.text('Fatou • Jupe'), findsOneWidget);
    await t.tap(find.text('Fatou • Jupe'));
    await settle(t);
    expect(find.text('Tour de taille : 70 cm'), findsOneWidget);
    expect(find.text('Dos : 40 cm'), findsNothing);
  });

  testWidgets('caissière : paiements et caisse', (t) async {
    await openShell(t, 'cashier', 'Caissière', 'cashier');
    expect(find.textContaining('Aucun couturier à payer'), findsOneWidget);
    await t.tap(find.text('Caisse'));
    await settle(t);
    expect(find.text('Recette'), findsOneWidget);
    expect(find.text("Aujourd'hui"), findsOneWidget);
  });
}
