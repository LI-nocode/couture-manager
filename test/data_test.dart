import 'package:couture_manager/data.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

late FakeFirebaseFirestore fs;

const users = {
  'admin': ['Admin', 'admin'],
  'manager': ['Gestionnaire', 'manager'],
  'cashier': ['Caissière', 'cashier'],
  'tailor1': ['Couturier A', 'tailor'],
  'tailor2': ['Couturier B', 'tailor'],
};

Future<void> seed() async {
  fs = FakeFirebaseFirestore();
  DB.i.fs = fs;
  for (final e in users.entries) {
    await fs.collection('users').doc(e.key).set({'login': e.key, 'name': e.value[0], 'role': e.value[1], 'active': true});
  }
  for (final g in defaultGarments) {
    await fs.collection('garments').doc(g).set({'name': g, 'active': true});
  }
  await fs.collection('meta').doc('setup').set({'created': nowIso()});
}

void loginAs(String id) {
  S.id = id;
  S.name = users[id]![0];
  S.role = users[id]![1];
  S.login = id;
}

Future<Doc> doc(String c, String id) async => (await DB.i.get(c, id))!;
Future<List<Doc>> all(String c) async => DB.i.list(fs.collection(c));
Matcher fails() => throwsA(isA<BusinessError>());

void main() {
  setUp(() async {
    await seed();
    loginAs('manager');
  });

  group('utilitaires', () {
    test('parseAmount accepte les formats français', () {
      expect(parseAmount('1500'), 1500);
      expect(parseAmount('1 500'), 1500);
      expect(parseAmount('1 500'), 1500);
      expect(parseAmount('12,5'), 12.5);
      expect(parseAmount(''), isNull);
      expect(parseAmount('abc'), isNull);
    });

    test('money formate en FCFA', () {
      expect(money(1500).replaceAll(RegExp(r'[\s  ]'), ' '), '1 500 FCFA');
    });

    test('le rôle admin s\'appelle Administrateur', () {
      expect(roleLabel('admin'), 'Administrateur');
    });

    test('measuresFor ne garde que les mesures utiles et renseignées', () {
      final m = {'Tour de taille': '80', 'Bassin': '', 'Dos': '40', 'Cuisse': '55'};
      expect(measuresFor(m, 'Pantalon'), {'Tour de taille': '80', 'Cuisse': '55'});
      expect(measuresFor(m, 'Inconnu'), {'Tour de taille': '80', 'Dos': '40', 'Cuisse': '55'});
      expect(measuresFor(null, 'Pantalon'), isEmpty);
    });

    test('Period : bornes incluses', () {
      final p = Period(DateTime(2026, 3, 1), DateTime(2026, 3, 31));
      expect(p.contains('2026-03-01T00:00:00.000'), isTrue);
      expect(p.contains('2026-03-31T23:59:59.000'), isTrue);
      expect(p.contains('2026-04-01T00:00:00.000'), isFalse);
      expect(p.contains('2026-02-28T23:59:59.000'), isFalse);
      expect(p.label, 'Du 01/03/2026 au 31/03/2026');
      expect(Period.all.contains('2020-01-01T00:00:00.000'), isTrue);
    });
  });

  group('équipe', () {
    test('contrôles à la création d\'un compte', () async {
      loginAs('admin');
      await expectLater(DB.i.checkNewUser('ab', 'Awa', 'tailor', '1234'), fails());
      await expectLater(DB.i.checkNewUser('awa', 'Awa', 'tailor', '12'), fails());
      await expectLater(DB.i.checkNewUser('awa', '', 'tailor', '1234'), fails());
      await expectLater(DB.i.checkNewUser('tailor1', 'Awa', 'tailor', '1234'), fails()); // déjà pris
      await DB.i.checkNewUser('awa.diop', 'Awa', 'tailor', '1234');
      await DB.i.createUserDoc('uid-awa', 'awa.diop', 'Awa', 'tailor');
      expect((await doc('users', 'uid-awa'))['role'], 'tailor');
    });

    test('seul l\'administrateur gère l\'équipe', () async {
      await expectLater(DB.i.checkNewUser('awa', 'Awa', 'tailor', '1234'), fails());
      loginAs('admin');
      await DB.i.setUserActive('tailor2', false);
      expect((await doc('users', 'tailor2'))['active'], false);
      await expectLater(DB.i.setUserActive('admin', false), fails());
    });
  });

  group('circuit commande → déclaration → validation → paiement', () {
    late String client;

    setUp(() async {
      client = await DB.i.createClient(name: 'Moussa', phone: '770000000', measures: {'Dos': '42', 'Col': '39,5', 'Bassin': ''});
    });

    Future<String> order({int qty = 3, String tailor = 'tailor1', bool dup = false}) =>
        DB.i.createOrder(client: client, garment: 'Chemise', tailor: tailor, qty: qty, due: '2030-01-01', allowDuplicate: dup);

    test('commande refusée sans tarif, quantité, date ou droits', () async {
      await expectLater(order(), fails());
      await DB.i.setTariff('tailor1', 'Chemise', 2000);
      await expectLater(order(qty: 0), fails());
      await expectLater(DB.i.createOrder(client: client, garment: 'Chemise', tailor: 'tailor1', qty: 1, due: '01/01/2030'), fails());
      loginAs('cashier');
      await expectLater(order(), fails());
      expect(await all('orders'), isEmpty);
    });

    test('doublon détecté, puis accepté si confirmé', () async {
      await DB.i.setTariff('tailor1', 'Chemise', 2000);
      await order();
      await expectLater(order(), throwsA(isA<DuplicateOrder>()));
      await order(qty: 4); // quantité différente : pas un doublon
      await order(dup: true);
      expect((await all('orders')).length, 3);
    });

    test('circuit complet avec paiement partiel', () async {
      await DB.i.setTariff('tailor1', 'Chemise', 2000);
      final id = await order();
      final o = await doc('orders', id);
      expect(o['clientName'], 'Moussa');
      expect(o['tailorName'], 'Couturier A');
      expect(measuresFor(o['measures'], 'Chemise'), {'Dos': '42', 'Col': '39.5'});

      await DB.i.setTariff('tailor1', 'Chemise', 9999); // ne change pas la commande déjà passée

      loginAs('tailor2');
      await expectLater(DB.i.declare(id, 1), fails()); // pas son travail
      loginAs('tailor1');
      await expectLater(DB.i.declare(id, 4), fails());
      await DB.i.declare(id, 3);

      loginAs('cashier');
      await expectLater(DB.i.pay(id, 100, 'CASH'), fails()); // pas encore validé

      loginAs('manager');
      await expectLater(DB.i.validate(id, 4), fails());
      await DB.i.validate(id, 2);
      expect((await doc('orders', id))['status'], 'TERMINEE');
      await expectLater(DB.i.validate(id, 2), fails());

      loginAs('tailor1');
      await expectLater(DB.i.declare(id, 3), fails());

      loginAs('cashier');
      expect(DB.dueOf(await doc('orders', id)), 4000);
      await expectLater(DB.i.pay(id, 5000, 'CASH'), fails());
      await expectLater(DB.i.pay(id, 1000, 'MOBILE_MONEY'), fails()); // référence obligatoire
      await DB.i.pay(id, 1500, 'CASH');
      expect(DB.dueOf(await doc('orders', id)), 2500);
      await DB.i.pay(id, 2500, 'MOBILE_MONEY', 'OM-123');
      expect(DB.dueOf(await doc('orders', id)), 0);
      await expectLater(DB.i.pay(id, 1, 'CASH'), fails());

      final t = await DB.i.totals();
      expect(t['out'], 4000);
      final actions = (await all('audit')).map((r) => r['action']).toSet();
      expect(actions, containsAll(['CREATE', 'TARIFF', 'ASSIGN', 'DECLARE', 'VALIDATE', 'PAY']));
    });

    test('rejet puis nouvelle déclaration', () async {
      await DB.i.setTariff('tailor1', 'Chemise', 1000);
      final id = await order(qty: 2);
      loginAs('tailor1');
      await DB.i.declare(id, 2);
      loginAs('manager');
      await DB.i.reject(id, 'Coutures de travers');
      final o = await doc('orders', id);
      expect(o['pstatus'], 'A_REPRENDRE');
      expect(o['prodNote'], 'Coutures de travers');
      loginAs('tailor1');
      await DB.i.declare(id, 2);
      loginAs('manager');
      await DB.i.validate(id, 2);
      expect(DB.dueOf(await doc('orders', id)), 2000);
    });

    group('corrections par l\'administrateur', () {
      late String id;
      setUp(() async {
        await DB.i.setTariff('tailor1', 'Chemise', 2000);
        id = await order(qty: 3);
        loginAs('tailor1');
        await DB.i.declare(id, 3);
        loginAs('manager');
        await DB.i.validate(id, 3);
        loginAs('cashier');
        await DB.i.pay(id, 4000, 'CASH');
      });

      test('seul l\'administrateur corrige ou supprime', () async {
        loginAs('manager');
        await expectLater(DB.i.cancelOrder(id, 'doublon'), fails());
        await expectLater(DB.i.updateOrder(id, qty: 3, due: '2030-01-01', note: '', cost: 1000), fails());
        loginAs('cashier');
        final cash = (await all('cash')).first;
        await expectLater(DB.i.cancelCash(cash['id'], 'erreur'), fails());
      });

      test('modification de commande contrôlée', () async {
        loginAs('admin');
        await expectLater(DB.i.updateOrder(id, qty: 2, due: '2030-01-01', note: '', cost: 2000), fails()); // < déclaré
        await expectLater(DB.i.updateOrder(id, qty: 3, due: '2030-01-01', note: '', cost: 1000), fails()); // déjà trop payé
        await DB.i.updateOrder(id, qty: 3, due: '2030-02-15', note: 'Boutons nacre', cost: 2500);
        final o = await doc('orders', id);
        expect(o['due'], '2030-02-15');
        expect(DB.dueOf(o), 3500);
        expect((await all('audit')).any((a) => a['action'] == 'UPDATE' && '${a['details']}'.contains('2030-02-15')), isTrue);
      });

      test('suppression d\'une commande en double : paiements annulés, hors des totaux', () async {
        loginAs('admin');
        await expectLater(DB.i.cancelOrder(id, ''), fails()); // motif obligatoire
        await DB.i.cancelOrder(id, 'Saisie en double');
        final o = await doc('orders', id);
        expect(o['cancelled'], true);
        expect(o['status'], 'ANNULEE');
        expect(DB.dueOf(o), 0);
        expect((await all('payments')).every(cancelled), isTrue);
        expect((await all('cash')).every(cancelled), isTrue);
        expect((await DB.i.totals())['out'], 0);
        expect((await all('audit')).any((a) => a['action'] == 'DELETE' && '${a['details']}'.contains('Saisie en double')), isTrue);
        await expectLater(DB.i.cancelOrder(id, 'encore'), fails());
        loginAs('tailor1');
        await expectLater(DB.i.declare(id, 1), fails());
      });

      test('suppression d\'un paiement : le montant redevient dû', () async {
        loginAs('admin');
        final cash = (await all('cash')).single;
        await expectLater(DB.i.updateCash(cash['id'], amount: 10, category: 'Loyer', description: ''), fails());
        await DB.i.cancelCash(cash['id'], 'Payé deux fois');
        expect(DB.dueOf(await doc('orders', id)), 6000);
        expect((await all('payments')).single['cancelled'], true);
        await expectLater(DB.i.cancelCash(cash['id'], 'encore'), fails());
      });
    });

    test('client supprimé seulement sans commande active', () async {
      await DB.i.setTariff('tailor1', 'Chemise', 1000);
      final id = await order();
      loginAs('admin');
      await expectLater(DB.i.cancelClient(client, 'doublon'), fails());
      await DB.i.cancelOrder(id, 'doublon');
      await DB.i.cancelClient(client, 'doublon');
      expect((await doc('clients', client))['cancelled'], true);
    });
  });

  group('caisse et bilan', () {
    test('recettes, dépenses, modification et suppression', () async {
      loginAs('cashier');
      await DB.i.addCash(kind: 'IN', category: 'Avance client', amount: 10000);
      final rent = await DB.i.addCash(kind: 'OUT', category: 'Loyer', amount: 3000, description: 'Décembre');
      await expectLater(DB.i.addCash(kind: 'OUT', category: 'Loyer', amount: 0), fails());
      expect(await DB.i.totals(), {'in': 10000, 'out': 3000, 'balance': 7000});
      await expectLater(DB.i.updateCash(rent, amount: 300, category: 'Loyer', description: ''), fails());
      loginAs('admin');
      await DB.i.updateCash(rent, amount: 300, category: 'Loyer', description: 'corrigé');
      expect((await DB.i.totals())['out'], 300);
      await DB.i.cancelCash(rent, 'erreur de saisie');
      expect((await DB.i.totals())['out'], 0);
    });

    test('bilan entre deux dates', () async {
      Future<void> cash(String created, String kind, String cat, num amount, {bool x = false}) =>
          fs.collection('cash').add({'kind': kind, 'category': cat, 'amount': amount, 'created': created, 'cancelled': x});
      await cash('2026-02-28T10:00:00.000', 'IN', 'Avance client', 99999);
      await cash('2026-03-01T08:00:00.000', 'IN', 'Avance client', 20000);
      await cash('2026-03-10T08:00:00.000', 'IN', 'Solde client', 5000);
      await cash('2026-03-15T08:00:00.000', 'OUT', 'Loyer', 7000);
      await cash('2026-03-16T08:00:00.000', 'OUT', 'Loyer', 7000, x: true); // annulé
      await cash('2026-03-31T23:00:00.000', 'OUT', 'Transport', 1000);
      await cash('2026-04-01T00:00:00.000', 'OUT', 'Loyer', 88888);
      Future<void> ord(String created, String? validated, int qty, int acc, {bool x = false}) => fs.collection('orders').add({
            'created': created,
            if (validated != null) 'validatedAt': validated,
            'qty': qty,
            'accepted': acc,
            'cost': 1000,
            'paid': 0,
            'pstatus': validated != null ? 'VALIDE' : 'A_FAIRE',
            'tailorName': 'Couturier A',
            'cancelled': x,
          });
      await ord('2026-03-02T09:00:00.000', '2026-03-05T09:00:00.000', 2, 2);
      await ord('2026-03-03T09:00:00.000', null, 5, 0);
      await ord('2026-03-04T09:00:00.000', null, 1, 0, x: true);
      await ord('2026-02-20T09:00:00.000', '2026-03-20T09:00:00.000', 3, 3);

      final b = await DB.i.bilan(Period(DateTime(2026, 3, 1), DateTime(2026, 3, 31)));
      expect(b.income, 25000);
      expect(b.expense, 8000);
      expect(b.balance, 17000);
      expect(b.incomeByCategory, {'Avance client': 20000, 'Solde client': 5000});
      expect(b.expenseByCategory, {'Loyer': 7000, 'Transport': 1000});
      expect(b.ordersCreated, 2);
      expect(b.piecesOrdered, 7);
      expect(b.ordersCancelled, 1);
      expect(b.cashCancelled, 1);
      expect(b.ordersValidated, 2);
      expect(b.piecesAccepted, 5);
      expect(b.laborValidated, 5000);
      expect(b.piecesByTailor, {'Couturier A': 5});
      expect(b.owedNow, 5000);
      expect(b.asText(), contains('Du 01/03/2026 au 31/03/2026'));
    });
  });
}
