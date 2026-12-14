import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

typedef Doc = Map<String, dynamic>;

String money(num n) => '${NumberFormat('#,##0', 'fr_FR').format(n)} FCFA';
String nowIso() => DateTime.now().toIso8601String();
String dayIso(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
String shortDate(Object? iso) {
  final s = '${iso ?? ''}';
  return s.length >= 16 ? s.substring(0, 16).replaceFirst('T', ' ') : s;
}

/// Lit un montant saisi en français : « 1 500 », « 1500,5 », « 1500.5 ».
double? parseAmount(String s) {
  final t = s.replaceAll(RegExp(r'[\s  ]'), '').replaceAll(',', '.');
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

num n(Object? v) => v is num ? v : 0;
bool cancelled(Doc d) => d['cancelled'] == true;

const statusLabels = {
  'A_FAIRE': 'À faire',
  'A_VALIDER': 'À valider',
  'VALIDE': 'Validé',
  'A_REPRENDRE': 'À reprendre',
  'EN_COURS': 'En cours',
  'TERMINEE': 'Terminée',
  'ANNULEE': 'Annulée',
};
String statusLabel(Object? s) => statusLabels[s] ?? '${s ?? ''}';

const roleLabels = {
  'admin': 'Administrateur',
  'manager': 'Gestionnaire',
  'cashier': 'Caissière',
  'tailor': 'Couturier',
};
String roleLabel(Object? r) => roleLabels[r] ?? '${r ?? ''}';

const defaultGarments = ['Pantalon', 'Chemise', 'Tunique', 'Gilet', 'Jupe', 'Robe'];
const incomeCategories = ['Avance client', 'Solde client', 'Vente prêt-à-porter', 'Apport', 'Autres recettes'];
const expenseCategories = ['Loyer', 'Électricité', 'Entretien', 'Fournitures', 'Transport', 'Autres'];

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
Map<String, String> measuresFor(Map? all, String garment) {
  final m = all ?? const {};
  final wanted = garmentMeasures[garment] ?? m.keys.map((k) => '$k').toList();
  return {
    for (final k in wanted)
      if ('${m[k] ?? ''}'.trim().isNotEmpty) k: '${m[k]}'.trim(),
  };
}

/// Session de l'utilisateur connecté.
class S {
  static String id = '', name = '', role = '', login = '';
  static bool get admin => role == 'admin';
  static void clear() => id = name = role = login = '';
}

/// Erreur métier affichée telle quelle à l'utilisateur.
class BusinessError implements Exception {
  final String message;
  BusinessError(this.message);
  @override
  String toString() => message;
}

/// Commande probablement saisie deux fois.
class DuplicateOrder extends BusinessError {
  DuplicateOrder(super.message);
}

/// Période de dates incluses ; null = sans limite.
class Period {
  final DateTime? from, to;
  const Period(this.from, this.to);
  static const all = Period(null, null);

  factory Period.today() {
    final d = DateTime.now();
    return Period(d, d);
  }
  factory Period.lastDays(int days) {
    final d = DateTime.now();
    return Period(d.subtract(Duration(days: days - 1)), d);
  }
  factory Period.thisMonth() {
    final d = DateTime.now();
    return Period(DateTime(d.year, d.month, 1), d);
  }

  String? get fromIso => from == null ? null : DateTime(from!.year, from!.month, from!.day).toIso8601String();
  String? get toIso => to == null ? null : DateTime(to!.year, to!.month, to!.day).add(const Duration(days: 1)).toIso8601String();

  bool contains(Object? iso) {
    if (iso is! String || iso.isEmpty) return false;
    return (fromIso == null || iso.compareTo(fromIso!) >= 0) && (toIso == null || iso.compareTo(toIso!) < 0);
  }

  String get label {
    final f = DateFormat('dd/MM/yyyy');
    if (from == null && to == null) return 'Toutes les dates';
    if (from == null) return "Jusqu'au ${f.format(to!)}";
    if (to == null) return 'Depuis le ${f.format(from!)}';
    if (dayIso(from!) == dayIso(to!)) return 'Le ${f.format(from!)}';
    return 'Du ${f.format(from!)} au ${f.format(to!)}';
  }
}

/// Bilan d'activité et de caisse sur une période.
class Bilan {
  final Period period;
  double income = 0, expense = 0, tailorPayments = 0, laborValidated = 0, owedNow = 0;
  int ordersCreated = 0, piecesOrdered = 0, ordersValidated = 0, piecesAccepted = 0, ordersCancelled = 0, cashCancelled = 0;
  final Map<String, double> incomeByCategory = {}, expenseByCategory = {};
  final Map<String, int> piecesByTailor = {};
  Bilan(this.period);

  double get balance => income - expense;

  String asText() {
    final b = StringBuffer()
      ..writeln('BILAN COUTURE MANAGER')
      ..writeln(period.label)
      ..writeln()
      ..writeln('Recettes : ${money(income)}');
    incomeByCategory.forEach((k, v) => b.writeln('  - $k : ${money(v)}'));
    b.writeln('Dépenses : ${money(expense)}');
    expenseByCategory.forEach((k, v) => b.writeln('  - $k : ${money(v)}'));
    b
      ..writeln('Solde : ${money(balance)}')
      ..writeln()
      ..writeln('Commandes enregistrées : $ordersCreated ($piecesOrdered pièces)')
      ..writeln('Commandes validées : $ordersValidated ($piecesAccepted pièces acceptées)')
      ..writeln('Main-d\'œuvre validée : ${money(laborValidated)}')
      ..writeln('Payé aux couturiers : ${money(tailorPayments)}')
      ..writeln('Reste dû aux couturiers (à ce jour) : ${money(owedNow)}');
    if (piecesByTailor.isNotEmpty) {
      b.writeln('Pièces acceptées par couturier :');
      piecesByTailor.forEach((k, v) => b.writeln('  - $k : $v'));
    }
    if (ordersCancelled + cashCancelled > 0) {
      b.writeln('Annulations : $ordersCancelled commande(s), $cashCancelled mouvement(s) de caisse');
    }
    return b.toString();
  }
}

class DB {
  DB._();
  static final i = DB._();

  late FirebaseFirestore fs;

  /// Appelé quand une écriture faite hors ligne est refusée plus tard par le serveur.
  void Function(String message)? onSyncError;

  CollectionReference<Doc> col(String name) => fs.collection(name);

  static Doc withId(DocumentSnapshot<Doc> d) => {...?d.data(), 'id': d.id};
  static List<Doc> docs(QuerySnapshot<Doc> s) => s.docs.map(withId).toList();

  Future<List<Doc>> list(Query<Doc> q) async => docs(await q.get());

  Future<Doc?> get(String collection, String id) async {
    final s = await col(collection).doc(id).get();
    return s.exists ? withId(s) : null;
  }

  Future<Doc> _must(String collection, String id, String what) async {
    final d = await get(collection, id);
    if (d == null) throw BusinessError('$what introuvable.');
    return d;
  }

  /// Filtre une requête sur une période (champ texte ISO), du plus récent au plus ancien.
  static Query<Doc> inPeriod(Query<Doc> q, String field, Period p) {
    if (p.fromIso != null) q = q.where(field, isGreaterThanOrEqualTo: p.fromIso);
    if (p.toIso != null) q = q.where(field, isLessThan: p.toIso);
    return q.orderBy(field, descending: true);
  }

  void _require(List<String> roles) {
    if (!roles.contains(S.role)) throw BusinessError('Action non autorisée pour le rôle ${roleLabel(S.role)}.');
  }

  void _audit(WriteBatch b, String action, String entity, String id, String details) {
    b.set(col('audit').doc(), {
      'user': S.id,
      'userName': S.name,
      'action': action,
      'entity': entity,
      'entityId': id,
      'details': details,
      'created': nowIso(),
    });
  }

  /// Hors ligne, Firestore garde l'écriture sur l'appareil et l'envoie au retour du réseau :
  /// on n'attend pas la confirmation du serveur plus de quelques secondes.
  Future<void> _commit(WriteBatch b) async {
    final f = b.commit();
    try {
      await f.timeout(const Duration(seconds: 4));
    } on TimeoutException {
      unawaited(f.catchError((Object e) => onSyncError?.call('Une opération a été refusée par le serveur : $e')));
    }
  }

  // ---------- Installation et équipe ----------

  Future<bool> isSetupDone() async => (await col('meta').doc('setup').get()).exists;

  /// Premier lancement : crée la fiche du premier administrateur et les vêtements de base.
  Future<void> setupFirstAdmin(String uid, String login, String name) async {
    final b = fs.batch();
    b.set(col('users').doc(uid), {'login': login, 'name': name, 'role': 'admin', 'active': true, 'created': nowIso()});
    b.set(col('meta').doc('setup'), {'created': nowIso(), 'by': uid});
    await b.commit();
    S.id = uid;
    S.name = name;
    S.role = 'admin';
    S.login = login;
    final g = fs.batch();
    for (final name in defaultGarments) {
      g.set(col('garments').doc(), {'name': name, 'active': true});
    }
    _audit(g, 'SETUP', 'app', uid, 'Installation par $name');
    await _commit(g);
  }

  static final loginPattern = RegExp(r'^[a-z0-9._-]{3,20}$');
  static final pinPattern = RegExp(r'^\d{4,6}$');

  /// Vérifie les données d'un nouveau compte avant sa création dans Firebase Auth.
  Future<void> checkNewUser(String login, String name, String role, String pin) async {
    _require(['admin']);
    if (name.trim().isEmpty) throw BusinessError('Le nom est obligatoire.');
    if (!loginPattern.hasMatch(login)) throw BusinessError('Identifiant : 3 à 20 caractères parmi a-z, 0-9, point, tiret.');
    if (!roleLabels.containsKey(role)) throw BusinessError('Rôle inconnu.');
    if (!pinPattern.hasMatch(pin)) throw BusinessError('Le PIN doit contenir 4 à 6 chiffres.');
    if ((await col('users').where('login', isEqualTo: login).get()).docs.isNotEmpty) {
      throw BusinessError('L\'identifiant « $login » est déjà utilisé.');
    }
  }

  Future<void> createUserDoc(String uid, String login, String name, String role) async {
    _require(['admin']);
    final b = fs.batch();
    b.set(col('users').doc(uid), {'login': login, 'name': name.trim(), 'role': role, 'active': true, 'created': nowIso()});
    _audit(b, 'CREATE', 'user', uid, '${name.trim()} ($login) ${roleLabel(role)}');
    await _commit(b);
  }

  Future<void> setUserActive(String uid, bool active) async {
    _require(['admin']);
    if (uid == S.id && !active) throw BusinessError('Vous ne pouvez pas désactiver votre propre compte.');
    final b = fs.batch();
    b.update(col('users').doc(uid), {'active': active});
    _audit(b, active ? 'ENABLE' : 'DISABLE', 'user', uid, active ? 'Compte réactivé' : 'Compte désactivé');
    await _commit(b);
  }

  // ---------- Clients et tarifs ----------

  Map<String, String> _measures(Map<String, String> m) {
    final out = <String, String>{};
    for (final e in m.entries) {
      final v = e.value.trim().replaceAll(',', '.');
      if (v.isEmpty) continue;
      final x = double.tryParse(v);
      if (x == null || x <= 0) throw BusinessError('Mesure « ${e.key} » invalide : ${e.value}');
      out[e.key] = v;
    }
    return out;
  }

  Future<String> createClient({required String name, String phone = '', String notes = '', Map<String, String> measures = const {}}) async {
    _require(['admin', 'manager']);
    if (name.trim().isEmpty) throw BusinessError('Le nom du client est obligatoire.');
    final ref = col('clients').doc();
    final b = fs.batch();
    b.set(ref, {'name': name.trim(), 'phone': phone.trim(), 'notes': notes.trim(), 'measures': _measures(measures), 'created': nowIso(), 'createdBy': S.id});
    _audit(b, 'CREATE', 'client', ref.id, name.trim());
    await _commit(b);
    return ref.id;
  }

  Future<void> updateClient(String id, {required String name, String phone = '', String notes = '', Map<String, String> measures = const {}}) async {
    _require(['admin', 'manager']);
    if (name.trim().isEmpty) throw BusinessError('Le nom du client est obligatoire.');
    final b = fs.batch();
    b.update(col('clients').doc(id), {'name': name.trim(), 'phone': phone.trim(), 'notes': notes.trim(), 'measures': _measures(measures)});
    _audit(b, 'UPDATE', 'client', id, name.trim());
    await _commit(b);
  }

  /// Suppression d'un client saisi par erreur (fiche conservée, marquée annulée).
  Future<void> cancelClient(String id, String reason) async {
    _require(['admin']);
    if (reason.trim().isEmpty) throw BusinessError('Indiquez le motif de la suppression.');
    final c = await _must('clients', id, 'Client');
    final open = (await list(col('orders').where('client', isEqualTo: id))).where((o) => !cancelled(o)).length;
    if (open > 0) throw BusinessError('Ce client a $open commande(s) active(s) : supprimez-les d\'abord.');
    final b = fs.batch();
    b.update(col('clients').doc(id), {'cancelled': true, 'cancelReason': reason.trim(), 'cancelledAt': nowIso(), 'cancelledBy': S.id});
    _audit(b, 'DELETE', 'client', id, '${c['name']} — ${reason.trim()}');
    await _commit(b);
  }

  static String tariffId(String tailor, String garment) => '${tailor}_$garment';

  Future<void> setTariff(String tailor, String garment, double cost) async {
    _require(['admin', 'manager']);
    if (cost <= 0) throw BusinessError('Le tarif doit être supérieur à 0.');
    final b = fs.batch();
    b.set(col('tariffs').doc(tariffId(tailor, garment)), {'tailor': tailor, 'garment': garment, 'cost': cost, 'updated': nowIso()});
    _audit(b, 'TARIFF', 'tariff', tariffId(tailor, garment), money(cost));
    await _commit(b);
  }

  // ---------- Commandes et production ----------

  Future<String> createOrder({
    required String client,
    required String garment,
    required String tailor,
    required int qty,
    required String due,
    String note = '',
    bool allowDuplicate = false,
  }) async {
    _require(['admin', 'manager']);
    if (qty <= 0) throw BusinessError('La quantité doit être supérieure à 0.');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(due) || DateTime.tryParse(due) == null) {
      throw BusinessError('Date limite invalide (format AAAA-MM-JJ).');
    }
    final c = await _must('clients', client, 'Client');
    final g = await _must('garments', garment, 'Vêtement');
    final t = await _must('users', tailor, 'Couturier');
    final tariff = await get('tariffs', tariffId(tailor, garment));
    if (tariff == null || n(tariff['cost']) <= 0) {
      throw BusinessError('Aucun tarif défini pour ${t['name']} et ${g['name']}. Renseignez-le dans « Tarifs ».');
    }
    if (!allowDuplicate) {
      final since = DateTime.now().subtract(const Duration(days: 1)).toIso8601String();
      final same = (await list(col('orders').where('client', isEqualTo: client))).where((o) =>
          !cancelled(o) && o['garment'] == garment && o['tailor'] == tailor && o['qty'] == qty && '${o['created']}'.compareTo(since) >= 0);
      if (same.isNotEmpty) {
        throw DuplicateOrder('Une commande identique (${c['name']}, $qty ${g['name']}, ${t['name']}) a déjà été enregistrée le ${shortDate(same.first['created'])}.');
      }
    }
    final ref = col('orders').doc();
    final b = fs.batch();
    b.set(ref, {
      'client': client,
      'clientName': c['name'],
      'garment': garment,
      'garmentName': g['name'],
      'tailor': tailor,
      'tailorName': t['name'],
      'qty': qty,
      'cost': n(tariff['cost']),
      'measures': c['measures'] ?? {},
      'due': due,
      'note': note.trim(),
      'status': 'EN_COURS',
      'pstatus': 'A_FAIRE',
      'declared': 0,
      'accepted': 0,
      'paid': 0,
      'created': nowIso(),
      'createdBy': S.id,
      'cancelled': false,
    });
    _audit(b, 'ASSIGN', 'order', ref.id, '${c['name']} • $qty ${g['name']} → ${t['name']}');
    await _commit(b);
    return ref.id;
  }

  Future<Doc> _order(String id) async {
    final o = await _must('orders', id, 'Commande');
    if (cancelled(o)) throw BusinessError('Cette commande a été annulée.');
    return o;
  }

  Future<void> declare(String id, int qty) async {
    final o = await _order(id);
    if (o['pstatus'] == 'VALIDE') throw BusinessError('Ce travail est déjà validé.');
    if (S.role == 'tailor' && o['tailor'] != S.id) throw BusinessError('Ce travail ne vous est pas affecté.');
    if (qty < 0 || qty > n(o['qty'])) throw BusinessError('Quantité invalide (0 à ${o['qty']}).');
    final b = fs.batch();
    b.update(col('orders').doc(id), {'declared': qty, 'pstatus': 'A_VALIDER', 'declaredAt': nowIso()});
    _audit(b, 'DECLARE', 'order', id, 'Quantité déclarée $qty');
    await _commit(b);
  }

  Future<void> validate(String id, int accepted) async {
    _require(['admin', 'manager']);
    final o = await _order(id);
    if (o['pstatus'] != 'A_VALIDER') throw BusinessError('Cette production n\'est pas en attente de validation.');
    if (accepted < 0 || accepted > n(o['declared'])) throw BusinessError('Quantité acceptée invalide (0 à ${o['declared']}).');
    final b = fs.batch();
    b.update(col('orders').doc(id), {'accepted': accepted, 'pstatus': 'VALIDE', 'status': 'TERMINEE', 'validatedAt': nowIso(), 'validatedBy': S.id});
    _audit(b, 'VALIDATE', 'order', id, 'Accepté : $accepted');
    await _commit(b);
  }

  Future<void> reject(String id, [String note = '']) async {
    _require(['admin', 'manager']);
    final o = await _order(id);
    if (o['pstatus'] != 'A_VALIDER') throw BusinessError('Cette production n\'est pas en attente de validation.');
    final b = fs.batch();
    b.update(col('orders').doc(id), {'accepted': 0, 'pstatus': 'A_REPRENDRE', 'prodNote': note.trim(), 'rejectedAt': nowIso(), 'validatedBy': S.id});
    _audit(b, 'REJECT', 'order', id, note.trim().isEmpty ? 'À reprendre' : 'À reprendre : ${note.trim()}');
    await _commit(b);
  }

  /// Correction d'une commande par l'administrateur.
  Future<void> updateOrder(String id, {required int qty, required String due, required String note, required double cost}) async {
    _require(['admin']);
    final o = await _order(id);
    if (qty <= 0) throw BusinessError('La quantité doit être supérieure à 0.');
    if (qty < n(o['declared'])) throw BusinessError('La quantité ne peut pas être inférieure à la quantité déjà déclarée (${o['declared']}).');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(due) || DateTime.tryParse(due) == null) throw BusinessError('Date limite invalide.');
    if (cost <= 0) throw BusinessError('Le tarif doit être supérieur à 0.');
    if (n(o['accepted']) * cost < n(o['paid'])) {
      throw BusinessError('Avec ce tarif, le couturier aurait reçu plus que dû (déjà payé ${money(n(o['paid']))}). Annulez d\'abord le paiement en trop.');
    }
    final changes = <String>[
      if (qty != n(o['qty'])) 'quantité ${o['qty']} → $qty',
      if (due != o['due']) 'échéance ${o['due']} → $due',
      if (cost != n(o['cost'])) 'tarif ${money(n(o['cost']))} → ${money(cost)}',
      if (note.trim() != (o['note'] ?? '')) 'instructions modifiées',
    ];
    if (changes.isEmpty) return;
    final b = fs.batch();
    b.update(col('orders').doc(id), {'qty': qty, 'due': due, 'note': note.trim(), 'cost': cost, 'updated': nowIso(), 'updatedBy': S.id});
    _audit(b, 'UPDATE', 'order', id, '${o['clientName']} : ${changes.join(', ')}');
    await _commit(b);
  }

  /// Suppression d'une commande saisie par erreur (doublon…) : la commande et ses paiements
  /// sont annulés et sortent des totaux, mais restent visibles dans le journal.
  Future<void> cancelOrder(String id, String reason) async {
    _require(['admin']);
    if (reason.trim().isEmpty) throw BusinessError('Indiquez le motif de la suppression.');
    final o = await _order(id);
    final pays = (await list(col('payments').where('order', isEqualTo: id))).where((p) => !cancelled(p)).toList();
    final cash = (await list(col('cash').where('order', isEqualTo: id))).where((c) => !cancelled(c)).toList();
    final stamp = {'cancelled': true, 'cancelReason': reason.trim(), 'cancelledAt': nowIso(), 'cancelledBy': S.id};
    final b = fs.batch();
    b.update(col('orders').doc(id), {...stamp, 'status': 'ANNULEE', 'paid': 0});
    for (final p in pays) {
      b.update(col('payments').doc(p['id']), stamp);
    }
    for (final c in cash) {
      b.update(col('cash').doc(c['id']), stamp);
    }
    final refund = pays.fold<num>(0, (s, p) => s + n(p['amount']));
    _audit(b, 'DELETE', 'order', id,
        '${o['clientName']} • ${o['qty']} ${o['garmentName']} — ${reason.trim()}${refund > 0 ? ' (paiements annulés : ${money(refund)})' : ''}');
    await _commit(b);
  }

  // ---------- Caisse ----------

  static double dueOf(Doc o) => cancelled(o) || o['pstatus'] != 'VALIDE' ? 0 : (n(o['accepted']) * n(o['cost']) - n(o['paid'])).toDouble();

  Future<void> pay(String orderId, double amount, String method, [String reference = '']) async {
    _require(['admin', 'cashier']);
    if (!['CASH', 'MOBILE_MONEY'].contains(method)) throw BusinessError('Mode de paiement inconnu.');
    if (method == 'MOBILE_MONEY' && reference.trim().isEmpty) throw BusinessError('La référence de transaction Mobile Money est obligatoire.');
    final o = await _order(orderId);
    final due = dueOf(o);
    if (due <= 0) throw BusinessError('Rien à payer pour ce travail.');
    if (amount <= 0 || amount > due + 0.001) throw BusinessError('Montant invalide (maximum ${money(due)}).');
    final pay = col('payments').doc();
    final b = fs.batch();
    b.set(pay, {
      'order': orderId,
      'tailor': o['tailor'],
      'tailorName': o['tailorName'],
      'amount': amount,
      'method': method,
      'reference': reference.trim(),
      'paidAt': nowIso(),
      'paidBy': S.id,
      'cancelled': false,
    });
    b.set(col('cash').doc(), {
      'kind': 'OUT',
      'category': 'Paiement couturier',
      'amount': amount,
      'description': '${o['tailorName']} - ${o['garmentName']} (${o['clientName']})',
      'method': method,
      'order': orderId,
      'payment': pay.id,
      'created': nowIso(),
      'createdBy': S.id,
      'cancelled': false,
    });
    b.update(col('orders').doc(orderId), {'paid': FieldValue.increment(amount)});
    _audit(b, 'PAY', 'order', orderId, '${o['tailorName']} : ${money(amount)} / $method');
    await _commit(b);
  }

  Future<String> addCash({required String kind, required String category, required double amount, String description = '', String method = 'CASH'}) async {
    _require(['admin', 'cashier']);
    if (kind != 'IN' && kind != 'OUT') throw BusinessError('Type de mouvement inconnu.');
    if (amount <= 0) throw BusinessError('Le montant doit être supérieur à 0.');
    final ref = col('cash').doc();
    final b = fs.batch();
    b.set(ref, {
      'kind': kind,
      'category': category,
      'amount': amount,
      'description': description.trim(),
      'method': method,
      'created': nowIso(),
      'createdBy': S.id,
      'cancelled': false,
    });
    _audit(b, kind == 'IN' ? 'INCOME' : 'EXPENSE', 'cash', ref.id, '$category ${money(amount)}');
    await _commit(b);
    return ref.id;
  }

  /// Correction d'un mouvement de caisse par l'administrateur.
  Future<void> updateCash(String id, {required double amount, required String category, required String description}) async {
    _require(['admin']);
    final c = await _must('cash', id, 'Mouvement');
    if (cancelled(c)) throw BusinessError('Ce mouvement a été annulé.');
    if (c['payment'] != null) throw BusinessError('Un paiement couturier ne se modifie pas : annulez-le puis refaites-le.');
    if (amount <= 0) throw BusinessError('Le montant doit être supérieur à 0.');
    final b = fs.batch();
    b.update(col('cash').doc(id), {'amount': amount, 'category': category, 'description': description.trim(), 'updated': nowIso(), 'updatedBy': S.id});
    _audit(b, 'UPDATE', 'cash', id, '${c['category']} ${money(n(c['amount']))} → $category ${money(amount)}');
    await _commit(b);
  }

  /// Suppression d'un mouvement saisi par erreur ; un paiement couturier annulé redevient dû.
  Future<void> cancelCash(String id, String reason) async {
    _require(['admin']);
    if (reason.trim().isEmpty) throw BusinessError('Indiquez le motif de la suppression.');
    final c = await _must('cash', id, 'Mouvement');
    if (cancelled(c)) throw BusinessError('Ce mouvement est déjà annulé.');
    final stamp = {'cancelled': true, 'cancelReason': reason.trim(), 'cancelledAt': nowIso(), 'cancelledBy': S.id};
    final b = fs.batch();
    b.update(col('cash').doc(id), stamp);
    if (c['payment'] != null) {
      b.update(col('payments').doc(c['payment']), stamp);
      b.update(col('orders').doc(c['order']), {'paid': FieldValue.increment(-n(c['amount']))});
    }
    _audit(b, 'DELETE', 'cash', id, '${c['category']} ${money(n(c['amount']))} — ${reason.trim()}');
    await _commit(b);
  }

  // ---------- Bilan ----------

  Future<Map<String, num>> totals([Period p = Period.all]) async {
    final cash = (await list(inPeriod(col('cash'), 'created', p))).where((c) => !cancelled(c));
    num inc = 0, out = 0;
    for (final c in cash) {
      if (c['kind'] == 'IN') {
        inc += n(c['amount']);
      } else {
        out += n(c['amount']);
      }
    }
    return {'in': inc, 'out': out, 'balance': inc - out};
  }

  Future<Bilan> bilan(Period p) async {
    final r = Bilan(p);
    for (final c in await list(inPeriod(col('cash'), 'created', p))) {
      if (cancelled(c)) {
        r.cashCancelled++;
        continue;
      }
      final a = n(c['amount']).toDouble(), cat = '${c['category']}';
      if (c['kind'] == 'IN') {
        r.income += a;
        r.incomeByCategory[cat] = (r.incomeByCategory[cat] ?? 0) + a;
      } else {
        r.expense += a;
        r.expenseByCategory[cat] = (r.expenseByCategory[cat] ?? 0) + a;
        if (c['payment'] != null) r.tailorPayments += a;
      }
    }
    for (final o in await list(inPeriod(col('orders'), 'created', p))) {
      if (cancelled(o)) {
        r.ordersCancelled++;
        continue;
      }
      r.ordersCreated++;
      r.piecesOrdered += n(o['qty']).toInt();
    }
    for (final o in await list(inPeriod(col('orders'), 'validatedAt', p))) {
      if (cancelled(o) || o['pstatus'] != 'VALIDE') continue;
      r.ordersValidated++;
      final acc = n(o['accepted']).toInt();
      r.piecesAccepted += acc;
      r.laborValidated += acc * n(o['cost']).toDouble();
      final t = '${o['tailorName']}';
      r.piecesByTailor[t] = (r.piecesByTailor[t] ?? 0) + acc;
    }
    for (final o in await list(col('orders').where('pstatus', isEqualTo: 'VALIDE'))) {
      r.owedNow += dueOf(o);
    }
    return r;
  }
}
