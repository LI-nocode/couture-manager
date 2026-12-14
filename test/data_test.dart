import 'package:couture_manager/data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<String> garmentId(String name) async => (await DB.i.q('SELECT id FROM garments WHERE name=?', [name])).first['id'] as String;

Future<String> status(String table, String id, [String col = 'status']) async => (await DB.i.q('SELECT $col FROM $table WHERE id=?', [id])).first[col] as String;

Future<String> productionOf(String orderId) async =>
    (await DB.i.q('SELECT p.id FROM production p JOIN items i ON i.id=p.item_id WHERE i.order_id=?', [orderId])).first['id'] as String;

void loginAs(String id, String role) {
  S.id = id;
  S.name = id;
  S.role = role;
}

void main() {
  sqfliteFfiInit();

  setUp(() async {
    await DB.i.init(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath);
    S.clear();
  });
  tearDown(() => DB.i.close());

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

    test('measuresFor ne garde que les mesures utiles et renseignées', () {
      const json = '{"Tour de taille":"80","Bassin":"","Dos":"40","Cuisse":"55"}';
      expect(measuresFor(json, 'Pantalon'), {'Tour de taille': '80', 'Cuisse': '55'});
      expect(measuresFor(json, 'Inconnu'), {'Tour de taille': '80', 'Dos': '40', 'Cuisse': '55'});
      expect(measuresFor(null, 'Pantalon'), isEmpty);
    });
  });

  group('comptes', () {
    test('données de démonstration créées', () async {
      expect((await DB.i.q('SELECT COUNT(*) n FROM users')).first['n'], 4);
      expect((await DB.i.q('SELECT COUNT(*) n FROM garments')).first['n'], 6);
    });

    test('authentification par PIN', () async {
      expect(await DB.i.authenticate('admin', '1234'), isNotNull);
      expect(await DB.i.authenticate('admin', '0000'), isNull);
      expect(await DB.i.authenticate('inconnu', '1234'), isNull);
    });

    test('création, désactivation et changement de PIN', () async {
      loginAs('admin', 'admin');
      expect(() => DB.i.createUser('Awa', 'tailor', '12'), throwsA(isA<BusinessError>()));
      expect(() => DB.i.createUser('Awa', 'tailor', 'abcd'), throwsA(isA<BusinessError>()));
      expect(() => DB.i.createUser('', 'tailor', '5678'), throwsA(isA<BusinessError>()));
      final id = await DB.i.createUser('Awa', 'tailor', '5678');
      expect(await DB.i.authenticate(id, '5678'), isNotNull);
      await DB.i.setUserActive(id, false);
      expect(await DB.i.authenticate(id, '5678'), isNull);
      await DB.i.setUserActive(id, true);
      await DB.i.changePin(id, '9999');
      expect(await DB.i.authenticate(id, '9999'), isNotNull);
      expect(() => DB.i.setUserActive('admin', false), throwsA(isA<BusinessError>()));
    });
  });

  group('circuit commande → déclaration → validation → paiement', () {
    late String client, chemise;

    setUp(() async {
      loginAs('manager', 'manager');
      client = await DB.i.createClient(name: 'Moussa', phone: '770000000', measures: {'Dos': '42', 'Col': '39,5', 'Bassin': ''});
      chemise = await garmentId('Chemise');
    });

    test('mesure invalide refusée', () async {
      expect(() => DB.i.createClient(name: 'X', measures: {'Dos': 'abc'}), throwsA(isA<BusinessError>()));
      expect(() => DB.i.createClient(name: '  '), throwsA(isA<BusinessError>()));
    });

    test('commande refusée sans tarif, quantité ou date valide', () async {
      expect(() => DB.i.createOrder(client: client, garment: chemise, tailor: 'tailor1', qty: 2, due: '2030-01-01'), throwsA(isA<BusinessError>()));
      await DB.i.setTariff('tailor1', chemise, 2000);
      expect(() => DB.i.createOrder(client: client, garment: chemise, tailor: 'tailor1', qty: 0, due: '2030-01-01'), throwsA(isA<BusinessError>()));
      expect(() => DB.i.createOrder(client: client, garment: chemise, tailor: 'tailor1', qty: 1, due: '01/01/2030'), throwsA(isA<BusinessError>()));
    });

    test('circuit complet avec paiement partiel', () async {
      await DB.i.setTariff('tailor1', chemise, 2000);
      final order = await DB.i.createOrder(client: client, garment: chemise, tailor: 'tailor1', qty: 3, due: '2030-01-01', note: 'Col mao');
      final pid = await productionOf(order);
      expect(await status('production', pid), 'A_FAIRE');

      // Les mesures sont figées dans la commande (virgule normalisée).
      final snap = (await DB.i.q('SELECT measures_snapshot m FROM items WHERE order_id=?', [order])).first['m'] as String;
      expect(measuresFor(snap, 'Chemise'), {'Dos': '42', 'Col': '39.5'});

      // Le tarif modifié après coup ne change pas la commande.
      await DB.i.setTariff('tailor1', chemise, 9999);

      loginAs('tailor1', 'tailor');
      expect(() => DB.i.declare(pid, 4), throwsA(isA<BusinessError>()));
      await DB.i.declare(pid, 3);
      expect(await status('production', pid), 'A_VALIDER');

      loginAs('cashier', 'cashier');
      expect(await DB.i.amountDue(pid), 0); // pas encore validé
      expect(() => DB.i.pay(pid, 100, 'CASH'), throwsA(isA<BusinessError>()));

      loginAs('manager', 'manager');
      expect(() => DB.i.validate(pid, 4), throwsA(isA<BusinessError>()));
      await DB.i.validate(pid, 2);
      expect(await status('production', pid), 'VALIDE');
      expect(await status('orders', order), 'TERMINEE');
      expect(() => DB.i.validate(pid, 2), throwsA(isA<BusinessError>()));

      loginAs('tailor1', 'tailor');
      expect(() => DB.i.declare(pid, 3), throwsA(isA<BusinessError>()));

      loginAs('cashier', 'cashier');
      expect(await DB.i.amountDue(pid), 4000);
      expect(() => DB.i.pay(pid, 5000, 'CASH'), throwsA(isA<BusinessError>()));
      expect(() => DB.i.pay(pid, 1000, 'MOBILE_MONEY'), throwsA(isA<BusinessError>()));
      await DB.i.pay(pid, 1500, 'CASH');
      expect(await DB.i.amountDue(pid), 2500);
      await DB.i.pay(pid, 2500, 'MOBILE_MONEY', 'OM-123');
      expect(await DB.i.amountDue(pid), 0);
      expect(() => DB.i.pay(pid, 1, 'CASH'), throwsA(isA<BusinessError>()));

      final t = await DB.i.totals();
      expect(t['out'], 4000);
      expect(t['balance'], -4000);

      final actions = (await DB.i.q('SELECT action FROM audit ORDER BY created')).map((r) => r['action']).toList();
      expect(actions, containsAll(['CREATE', 'TARIFF', 'ASSIGN', 'DECLARE', 'VALIDATE', 'PAY']));
      expect((await DB.i.q('SELECT COUNT(*) n FROM sync_queue')).first['n'], actions.length);
    });

    test('rejet puis nouvelle déclaration', () async {
      await DB.i.setTariff('tailor1', chemise, 1000);
      final pid = await productionOf(await DB.i.createOrder(client: client, garment: chemise, tailor: 'tailor1', qty: 2, due: '2030-01-01'));
      loginAs('tailor1', 'tailor');
      await DB.i.declare(pid, 2);
      loginAs('manager', 'manager');
      await DB.i.reject(pid, 'Coutures de travers');
      expect(await status('production', pid), 'A_REPRENDRE');
      expect(await status('production', pid, 'note'), 'Coutures de travers');
      expect(() => DB.i.reject(pid), throwsA(isA<BusinessError>()));
      loginAs('tailor1', 'tailor');
      await DB.i.declare(pid, 2);
      loginAs('manager', 'manager');
      await DB.i.validate(pid, 2);
      expect(await DB.i.amountDue(pid), 2000);
    });

    test('un couturier ne déclare pas le travail d\'un autre', () async {
      loginAs('admin', 'admin');
      final other = await DB.i.createUser('Couturier B', 'tailor', '4321');
      loginAs('manager', 'manager');
      await DB.i.setTariff(other, chemise, 1000);
      final pid = await productionOf(await DB.i.createOrder(client: client, garment: chemise, tailor: other, qty: 1, due: '2030-01-01'));
      loginAs('tailor1', 'tailor');
      expect(() => DB.i.declare(pid, 1), throwsA(isA<BusinessError>()));
    });
  });

  group('caisse', () {
    test('recettes et dépenses', () async {
      loginAs('cashier', 'cashier');
      await DB.i.addCash(kind: 'IN', category: 'Avance client', amount: 10000);
      await DB.i.addCash(kind: 'OUT', category: 'Loyer', amount: 3000, description: 'Décembre');
      expect(() => DB.i.addCash(kind: 'OUT', category: 'Loyer', amount: 0), throwsA(isA<BusinessError>()));
      expect(() => DB.i.addCash(kind: 'X', category: 'Loyer', amount: 10), throwsA(isA<BusinessError>()));
      final t = await DB.i.totals();
      expect(t, {'in': 10000, 'out': 3000, 'balance': 7000});
    });
  });
}
