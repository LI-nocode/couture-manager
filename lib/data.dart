import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

const uid = Uuid();

String pinHash(String s) => sha256.convert(utf8.encode('couture-manager::$s')).toString();
String money(num n) => '${NumberFormat('#,##0', 'fr_FR').format(n)} FCFA';
String nowIso() => DateTime.now().toIso8601String();

/// Lit un montant saisi en français : « 1 500 », « 1500,5 », « 1500.5 ».
double? parseAmount(String s) {
  final t = s.replaceAll(RegExp(r'[\s  ]'), '').replaceAll(',', '.');
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

const statusLabels = {
  'A_FAIRE': 'À faire',
  'A_VALIDER': 'À valider',
  'VALIDE': 'Validé',
  'A_REPRENDRE': 'À reprendre',
  'EN_COURS': 'En cours',
  'TERMINEE': 'Terminée',
};
String statusLabel(Object? s) => statusLabels[s] ?? '${s ?? ''}';

const roleLabels = {
  'admin': 'Investisseur',
  'manager': 'Gestionnaire',
  'cashier': 'Caissière',
  'tailor': 'Couturier',
};
String roleLabel(Object? r) => roleLabels[r] ?? '${r ?? ''}';

const measureFields = [
  'Dos', 'Épaules', 'Poitrine', 'Longueur manche', 'Tour manche', 'Longueur taille',
  'Tour de taille', 'Col', 'Bassin', 'Cuisse', 'Genoux', 'Longueur pantalon',
  'Bas pantalon', 'Longueur jupe', 'Poignet', 'Pinces', 'Longueur camisole',
  'Longueur robe', 'Longueur chemise', 'Ceinture', 'Frappe',
];

const garmentMeasures = <String, List<String>>{
  'Pantalon': ['Tour de taille', 'Bassin', 'Cuisse', 'Genoux', 'Longueur pantalon', 'Bas pantalon', 'Ceinture'],
  'Chemise': ['Dos', 'Épaules', 'Poitrine', 'Longueur manche', 'Tour manche', 'Col', 'Longueur chemise', 'Poignet'],
  'Tunique': ['Dos', 'Épaules', 'Poitrine', 'Longueur manche', 'Tour manche', 'Longueur taille', 'Tour de taille', 'Col', 'Bassin', 'Poignet'],
  'Gilet': ['Dos', 'Épaules', 'Poitrine', 'Longueur taille', 'Col'],
  'Jupe': ['Tour de taille', 'Bassin', 'Longueur jupe', 'Ceinture'],
  'Robe': ['Dos', 'Épaules', 'Poitrine', 'Longueur manche', 'Tour manche', 'Tour de taille', 'Bassin', 'Longueur robe', 'Pinces'],
};

/// Mesures non vides utiles pour un vêtement donné (toutes si le vêtement est inconnu).
Map<String, String> measuresFor(String? measuresJson, String garment) {
  final all = (jsonDecode(measuresJson ?? '{}') as Map<String, dynamic>?) ?? {};
  final wanted = garmentMeasures[garment] ?? all.keys.toList();
  return {
    for (final k in wanted)
      if ((all[k] ?? '').toString().trim().isNotEmpty) k: all[k].toString().trim(),
  };
}

/// Session de l'utilisateur connecté.
class S {
  static String id = '', name = '', role = '';
  static bool get manager => role == 'manager' || role == 'admin';
  static bool get cashier => role == 'cashier' || role == 'admin';
  static bool get admin => role == 'admin';
  static void clear() => id = name = role = '';
}

/// Erreur métier affichée telle quelle à l'utilisateur.
class BusinessError implements Exception {
  final String message;
  BusinessError(this.message);
  @override
  String toString() => message;
}

const schema = [
  'CREATE TABLE users(id TEXT PRIMARY KEY,name TEXT,role TEXT,pin TEXT,active INTEGER DEFAULT 1)',
  'CREATE TABLE clients(id TEXT PRIMARY KEY,name TEXT,phone TEXT,notes TEXT,measures TEXT,created TEXT)',
  'CREATE TABLE garments(id TEXT PRIMARY KEY,name TEXT,active INTEGER DEFAULT 1)',
  'CREATE TABLE tariffs(id TEXT PRIMARY KEY,tailor TEXT,garment TEXT,cost REAL,UNIQUE(tailor,garment))',
  'CREATE TABLE orders(id TEXT PRIMARY KEY,client TEXT,due TEXT,note TEXT,status TEXT,created TEXT)',
  'CREATE TABLE items(id TEXT PRIMARY KEY,order_id TEXT,garment TEXT,tailor TEXT,qty INTEGER,cost REAL,measures_snapshot TEXT)',
  'CREATE TABLE production(id TEXT PRIMARY KEY,item_id TEXT,tailor TEXT,declared INTEGER DEFAULT 0,accepted INTEGER DEFAULT 0,status TEXT,note TEXT,declared_at TEXT,validated_at TEXT,validated_by TEXT)',
  'CREATE TABLE payments(id TEXT PRIMARY KEY,production TEXT,amount REAL,method TEXT,reference TEXT,paid_at TEXT,paid_by TEXT)',
  'CREATE TABLE cash(id TEXT PRIMARY KEY,kind TEXT,category TEXT,amount REAL,description TEXT,method TEXT,created TEXT,created_by TEXT)',
  'CREATE TABLE audit(id TEXT PRIMARY KEY,user_id TEXT,action TEXT,entity TEXT,entity_id TEXT,details TEXT,created TEXT)',
  'CREATE TABLE sync_queue(id TEXT PRIMARY KEY,entity TEXT,entity_id TEXT,action TEXT,payload TEXT,created TEXT,synced INTEGER DEFAULT 0)',
];

class DB {
  DB._();
  static final i = DB._();
  late Database d;

  /// [factory] et [path] permettent les tests (sqflite_common_ffi, base en mémoire).
  Future<void> init({DatabaseFactory? factory, String? path}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await f.getDatabasesPath(), 'couture_manager.db');
    d = await f.openDatabase(dbPath, options: OpenDatabaseOptions(version: 2, onCreate: _create, onUpgrade: _upgrade));
  }

  static Future<void> _create(Database db, int v) async {
    for (final q in schema) {
      await db.execute(q);
    }
    for (final u in [
      ['admin', 'Investisseur', 'admin'],
      ['manager', 'Gestionnaire', 'manager'],
      ['cashier', 'Caissière', 'cashier'],
      ['tailor1', 'Couturier A', 'tailor'],
    ]) {
      await db.insert('users', {'id': u[0], 'name': u[1], 'role': u[2], 'pin': pinHash('1234')});
    }
    for (final g in ['Pantalon', 'Chemise', 'Tunique', 'Gilet', 'Jupe', 'Robe']) {
      await db.insert('garments', {'id': uid.v4(), 'name': g});
    }
  }

  static Future<void> _upgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) await db.execute('ALTER TABLE items ADD COLUMN measures_snapshot TEXT');
  }

  Future<void> close() => d.close();

  Future<List<Map<String, Object?>>> q(String sql, [List<Object?> a = const []]) => d.rawQuery(sql, a);

  Future<void> log(String action, String entity, String id, String details, [DatabaseExecutor? ex]) async {
    final e = ex ?? d;
    final now = nowIso();
    await e.insert('audit', {'id': uid.v4(), 'user_id': S.id, 'action': action, 'entity': entity, 'entity_id': id, 'details': details, 'created': now});
    await e.insert('sync_queue', {'id': uid.v4(), 'entity': entity, 'entity_id': id, 'action': action, 'payload': jsonEncode({'details': details}), 'created': now});
  }

  // ---------- Authentification et équipe ----------

  /// Renvoie l'utilisateur si le PIN est bon et le compte actif, sinon null.
  Future<Map<String, Object?>?> authenticate(String userId, String pin) async {
    final r = await q('SELECT * FROM users WHERE id=? AND active=1', [userId]);
    if (r.isEmpty || r.first['pin'] != pinHash(pin)) return null;
    return r.first;
  }

  Future<String> createUser(String name, String role, String pin) async {
    if (name.trim().isEmpty) throw BusinessError('Le nom est obligatoire.');
    if (!roleLabels.containsKey(role)) throw BusinessError('Rôle inconnu.');
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) throw BusinessError('Le PIN doit contenir 4 à 6 chiffres.');
    final id = uid.v4();
    await d.insert('users', {'id': id, 'name': name.trim(), 'role': role, 'pin': pinHash(pin)});
    await log('CREATE', 'user', id, '${name.trim()} $role');
    return id;
  }

  Future<void> setUserActive(String id, bool active) async {
    if (id == S.id && !active) throw BusinessError('Vous ne pouvez pas désactiver votre propre compte.');
    await d.update('users', {'active': active ? 1 : 0}, where: 'id=?', whereArgs: [id]);
    await log(active ? 'ENABLE' : 'DISABLE', 'user', id, active ? 'Compte réactivé' : 'Compte désactivé');
  }

  Future<void> changePin(String id, String pin) async {
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) throw BusinessError('Le PIN doit contenir 4 à 6 chiffres.');
    await d.update('users', {'pin': pinHash(pin)}, where: 'id=?', whereArgs: [id]);
    await log('PIN', 'user', id, 'PIN modifié');
  }

  // ---------- Clients et tarifs ----------

  Future<String> createClient({required String name, String phone = '', String notes = '', Map<String, String> measures = const {}}) async {
    if (name.trim().isEmpty) throw BusinessError('Le nom du client est obligatoire.');
    for (final e in measures.entries) {
      if (e.value.trim().isNotEmpty && (parseAmount(e.value) == null || parseAmount(e.value)! <= 0)) {
        throw BusinessError('Mesure « ${e.key} » invalide : ${e.value}');
      }
    }
    final id = uid.v4();
    await d.insert('clients', {
      'id': id,
      'name': name.trim(),
      'phone': phone.trim(),
      'notes': notes.trim(),
      'measures': jsonEncode({for (final e in measures.entries) e.key: e.value.trim().replaceAll(',', '.')}),
      'created': nowIso(),
    });
    await log('CREATE', 'client', id, name.trim());
    return id;
  }

  Future<void> setTariff(String tailor, String garment, double cost) async {
    if (cost < 0) throw BusinessError('Le tarif ne peut pas être négatif.');
    await d.insert('tariffs', {'id': uid.v4(), 'tailor': tailor, 'garment': garment, 'cost': cost}, conflictAlgorithm: ConflictAlgorithm.replace);
    await log('TARIFF', 'tariff', '${tailor}_$garment', money(cost));
  }

  // ---------- Commandes et production ----------

  Future<String> createOrder({required String client, required String garment, required String tailor, required int qty, required String due, String note = ''}) async {
    if (qty <= 0) throw BusinessError('La quantité doit être supérieure à 0.');
    final dueDate = DateTime.tryParse(due);
    if (dueDate == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(due)) throw BusinessError('Date limite invalide (format AAAA-MM-JJ).');
    final ts = await q('SELECT cost FROM tariffs WHERE tailor=? AND garment=?', [tailor, garment]);
    if (ts.isEmpty || (ts.first['cost'] as num) <= 0) {
      throw BusinessError('Aucun tarif défini pour ce couturier et ce vêtement. Renseignez-le dans « Tarifs ».');
    }
    final cost = (ts.first['cost'] as num).toDouble();
    final cm = await q('SELECT measures FROM clients WHERE id=?', [client]);
    if (cm.isEmpty) throw BusinessError('Client introuvable.');
    final snap = (cm.first['measures'] as String?) ?? '{}';
    final oid = uid.v4(), iid = uid.v4(), pid = uid.v4();
    await d.transaction((tx) async {
      await tx.insert('orders', {'id': oid, 'client': client, 'due': due, 'note': note.trim(), 'status': 'EN_COURS', 'created': nowIso()});
      await tx.insert('items', {'id': iid, 'order_id': oid, 'garment': garment, 'tailor': tailor, 'qty': qty, 'cost': cost, 'measures_snapshot': snap});
      await tx.insert('production', {'id': pid, 'item_id': iid, 'tailor': tailor, 'status': 'A_FAIRE'});
      await log('ASSIGN', 'order', oid, 'Quantité $qty, couturier $tailor', tx);
    });
    return oid;
  }

  Future<Map<String, Object?>> _production(String pid) async {
    final r = await q('SELECT p.*,i.qty,i.cost,i.order_id FROM production p JOIN items i ON i.id=p.item_id WHERE p.id=?', [pid]);
    if (r.isEmpty) throw BusinessError('Production introuvable.');
    return r.first;
  }

  Future<void> declare(String pid, int n) async {
    final r = await _production(pid);
    if (r['status'] == 'VALIDE') throw BusinessError('Ce travail est déjà validé.');
    if (S.role == 'tailor' && r['tailor'] != S.id) throw BusinessError('Ce travail ne vous est pas affecté.');
    if (n < 0 || n > (r['qty'] as int)) throw BusinessError('Quantité invalide (0 à ${r['qty']}).');
    await d.update('production', {'declared': n, 'status': 'A_VALIDER', 'declared_at': nowIso()}, where: 'id=?', whereArgs: [pid]);
    await log('DECLARE', 'production', pid, 'Quantité déclarée $n');
  }

  Future<void> validate(String pid, int accepted) async {
    final r = await _production(pid);
    if (r['status'] != 'A_VALIDER') throw BusinessError('Cette production n\'est pas en attente de validation.');
    if (accepted < 0 || accepted > (r['declared'] as int)) throw BusinessError('Quantité acceptée invalide (0 à ${r['declared']}).');
    await d.transaction((tx) async {
      await tx.update('production', {'accepted': accepted, 'status': 'VALIDE', 'validated_at': nowIso(), 'validated_by': S.id}, where: 'id=?', whereArgs: [pid]);
      final open = await tx.rawQuery("SELECT COUNT(*) n FROM production p JOIN items i ON i.id=p.item_id WHERE i.order_id=? AND p.status<>'VALIDE'", [r['order_id']]);
      if ((open.first['n'] as int) == 0) {
        await tx.update('orders', {'status': 'TERMINEE'}, where: 'id=?', whereArgs: [r['order_id']]);
      }
      await log('VALIDATE', 'production', pid, 'Accepté : $accepted', tx);
    });
  }

  Future<void> reject(String pid, [String note = '']) async {
    final r = await _production(pid);
    if (r['status'] != 'A_VALIDER') throw BusinessError('Cette production n\'est pas en attente de validation.');
    await d.update('production', {'accepted': 0, 'status': 'A_REPRENDRE', 'note': note, 'validated_at': nowIso(), 'validated_by': S.id}, where: 'id=?', whereArgs: [pid]);
    await log('REJECT', 'production', pid, note.isEmpty ? 'À reprendre' : 'À reprendre : $note');
  }

  // ---------- Caisse ----------

  Future<double> amountDue(String pid) async {
    final r = await q('SELECT p.accepted,p.status,i.cost,(SELECT COALESCE(SUM(amount),0) FROM payments WHERE production=p.id) paid FROM production p JOIN items i ON i.id=p.item_id WHERE p.id=?', [pid]);
    if (r.isEmpty) throw BusinessError('Production introuvable.');
    final x = r.first;
    if (x['status'] != 'VALIDE') return 0;
    return (x['accepted'] as num) * (x['cost'] as num) - (x['paid'] as num).toDouble();
  }

  Future<void> pay(String pid, double amount, String method, [String reference = '']) async {
    if (!['CASH', 'MOBILE_MONEY'].contains(method)) throw BusinessError('Mode de paiement inconnu.');
    if (method == 'MOBILE_MONEY' && reference.trim().isEmpty) throw BusinessError('La référence de transaction Mobile Money est obligatoire.');
    final due = await amountDue(pid);
    if (due <= 0) throw BusinessError('Rien à payer pour ce travail.');
    if (amount <= 0 || amount > due + 0.001) throw BusinessError('Montant invalide (maximum ${money(due)}).');
    final info = await q('SELECT u.name tailor,g.name garment FROM production p JOIN items i ON i.id=p.item_id JOIN garments g ON g.id=i.garment JOIN users u ON u.id=p.tailor WHERE p.id=?', [pid]);
    final desc = info.isEmpty ? '' : '${info.first['tailor']} - ${info.first['garment']}';
    await d.transaction((tx) async {
      await tx.insert('payments', {'id': uid.v4(), 'production': pid, 'amount': amount, 'method': method, 'reference': reference.trim(), 'paid_at': nowIso(), 'paid_by': S.id});
      await tx.insert('cash', {'id': uid.v4(), 'kind': 'OUT', 'category': 'Paiement couturier', 'amount': amount, 'description': desc, 'method': method, 'created': nowIso(), 'created_by': S.id});
      await log('PAY', 'production', pid, '${money(amount)} / $method', tx);
    });
  }

  Future<String> addCash({required String kind, required String category, required double amount, String description = '', String method = 'CASH'}) async {
    if (kind != 'IN' && kind != 'OUT') throw BusinessError('Type de mouvement inconnu.');
    if (amount <= 0) throw BusinessError('Le montant doit être supérieur à 0.');
    final id = uid.v4();
    await d.insert('cash', {'id': id, 'kind': kind, 'category': category, 'amount': amount, 'description': description.trim(), 'method': method, 'created': nowIso(), 'created_by': S.id});
    await log(kind == 'IN' ? 'INCOME' : 'EXPENSE', 'cash', id, '$category ${money(amount)}');
    return id;
  }

  Future<Map<String, num>> totals() async {
    final r = await q("SELECT (SELECT COALESCE(SUM(amount),0) FROM cash WHERE kind='IN') inc,(SELECT COALESCE(SUM(amount),0) FROM cash WHERE kind='OUT') out");
    final inc = r.first['inc'] as num, out = r.first['out'] as num;
    return {'in': inc, 'out': out, 'balance': inc - out};
  }
}
