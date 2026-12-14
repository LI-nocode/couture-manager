import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'data.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DB.i.init();
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext c) => MaterialApp(
        title: 'COUTURE MANAGER',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff145c50)), useMaterial3: true),
        home: const Login(),
      );
}

// ---------- Aides d'interface ----------

Widget txt(String s, {bool bold = false}) => Text(s, style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal));

Widget input(TextEditingController c, String label, {bool number = false, bool decimal = false, bool obscure = false, Key? key}) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        key: key,
        controller: c,
        obscureText: obscure,
        keyboardType: number ? TextInputType.numberWithOptions(decimal: decimal) : TextInputType.text,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
      ),
    );

Widget metric(String title, String value) => Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          txt(title),
          const SizedBox(height: 8),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17))),
        ]),
      ),
    );

Widget loading() => const Center(child: CircularProgressIndicator());
Widget empty(String s) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey))));

Future<void> dialog(BuildContext c, String title, Widget body, List<Widget> actions) =>
    showDialog<void>(context: c, builder: (x) => AlertDialog(title: Text(title), content: SingleChildScrollView(child: body), actions: actions));

void toast(BuildContext c, String msg) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(msg)));

/// Exécute une action métier ; affiche le message si elle échoue. Renvoie true si elle réussit.
Future<bool> guard(BuildContext c, Future<void> Function() f) async {
  try {
    await f();
    return true;
  } on BusinessError catch (e) {
    if (c.mounted) toast(c, e.message);
    return false;
  } catch (e) {
    if (c.mounted) toast(c, 'Erreur : $e');
    return false;
  }
}

/// Liste chargée depuis la base, rechargée à chaque setState.
Widget listOf(Future<List<Map<String, Object?>>> future, String emptyText, Widget Function(Map<String, Object?>) item) => FutureBuilder(
      future: future,
      builder: (c, s) {
        if (s.hasError) return empty('Erreur : ${s.error}');
        if (!s.hasData) return loading();
        if (s.data!.isEmpty) return empty(emptyText);
        return ListView(padding: const EdgeInsets.only(bottom: 88), children: s.data!.map(item).toList());
      },
    );

// ---------- Connexion et navigation ----------

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  List<Map<String, Object?>>? users;
  String? user;
  final pin = TextEditingController();
  String error = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    pin.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final r = await DB.i.q('SELECT * FROM users WHERE active=1 ORDER BY role,name');
    if (!mounted) return;
    setState(() {
      users = r;
      user = r.isEmpty ? null : r.first['id'] as String;
    });
  }

  Future<void> go() async {
    if (user == null) return;
    final u = await DB.i.authenticate(user!, pin.text);
    if (!mounted) return;
    if (u == null) {
      setState(() => error = 'PIN incorrect');
      return;
    }
    S.id = u['id'] as String;
    S.name = u['name'] as String;
    S.role = u['role'] as String;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const Shell()));
  }

  @override
  Widget build(BuildContext c) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: users == null
                      ? loading()
                      : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          const Icon(Icons.content_cut, size: 64),
                          const Text('COUTURE MANAGER', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 24),
                          DropdownButtonFormField<String>(
                            key: const Key('login-user'),
                            isExpanded: true,
                            initialValue: user,
                            items: users!.map((u) => DropdownMenuItem(value: u['id'] as String, child: Text('${u['name']} • ${roleLabel(u['role'])}', overflow: TextOverflow.ellipsis))).toList(),
                            onChanged: (v) => setState(() => user = v),
                            decoration: const InputDecoration(labelText: 'Compte'),
                          ),
                          TextField(
                            key: const Key('login-pin'),
                            controller: pin,
                            obscureText: true,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'PIN'),
                            onSubmitted: (_) => go(),
                          ),
                          const SizedBox(height: 8),
                          Text(error, style: const TextStyle(color: Colors.red)),
                          const SizedBox(height: 8),
                          FilledButton(key: const Key('login-go'), onPressed: go, child: const Text('Connexion')),
                          const SizedBox(height: 16),
                          const Text('Comptes de démonstration : PIN 1234 — à changer avant usage réel', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
                        ]),
                ),
              ),
            ),
          ),
        ),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int index = 0;

  @override
  Widget build(BuildContext c) {
    final pages = <Widget>[], labels = <String>[], icons = <IconData>[];
    void add(Widget page, String label, IconData icon) {
      pages.add(page);
      labels.add(label);
      icons.add(icon);
    }

    switch (S.role) {
      case 'tailor':
        add(const TailorPage(), 'Mes travaux', Icons.content_cut);
        add(const MyPaymentsPage(), 'Mes paiements', Icons.payments);
      case 'admin':
        add(const InvestorDashboard(), 'Pilotage', Icons.insights);
        add(const FinancePage(readOnly: true), 'Finances', Icons.account_balance_wallet);
        add(const AuditPage(), 'Journal', Icons.history);
        add(const UsersPage(), 'Équipe', Icons.people);
      case 'manager':
        add(const Dashboard(), 'Accueil', Icons.dashboard);
        add(const ClientsPage(), 'Clients', Icons.people);
        add(const OrdersPage(), 'Commandes', Icons.assignment);
        add(const ValidatePage(), 'Validation', Icons.fact_check);
        add(const TariffsPage(), 'Tarifs', Icons.price_change);
      case 'cashier':
        add(const CashierPage(), 'Paiements', Icons.point_of_sale);
        add(const FinancePage(), 'Caisse', Icons.account_balance_wallet);
    }
    if (pages.isEmpty) add(empty('Rôle inconnu'), 'Accueil', Icons.home);
    if (index >= pages.length) index = 0;

    final body = pages[index];
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          const Text('COUTURE MANAGER'),
          Text('${S.name} • ${roleLabel(S.role)}', style: const TextStyle(fontSize: 11)),
        ]),
        actions: [
          IconButton(
            tooltip: 'Déconnexion',
            icon: const Icon(Icons.logout),
            onPressed: () {
              S.clear();
              Navigator.pushReplacement(c, MaterialPageRoute(builder: (_) => const Login()));
            },
          ),
        ],
      ),
      body: body,
      // NavigationBar exige au moins 2 destinations.
      bottomNavigationBar: pages.length < 2
          ? null
          : NavigationBar(
              selectedIndex: index,
              onDestinationSelected: (v) => setState(() => index = v),
              destinations: List.generate(labels.length, (i) => NavigationDestination(icon: Icon(icons[i]), label: labels[i])),
            ),
    );
  }
}

// ---------- Tableaux de bord ----------

class Dashboard extends StatelessWidget {
  const Dashboard({super.key});
  Future<List<Map<String, Object?>>> data() => DB.i.q(
      "SELECT (SELECT COUNT(*) FROM clients) clients,(SELECT COUNT(*) FROM orders WHERE status='EN_COURS') orders,(SELECT COUNT(*) FROM production WHERE status='A_VALIDER') pending,(SELECT COUNT(*) FROM orders WHERE status='EN_COURS' AND due<date('now')) late,(SELECT COALESCE(SUM(amount),0) FROM cash WHERE kind='IN') inc,(SELECT COALESCE(SUM(amount),0) FROM cash WHERE kind='OUT') out");

  @override
  Widget build(BuildContext c) => FutureBuilder(
        future: data(),
        builder: (c, s) {
          if (!s.hasData) return loading();
          final r = s.data!.first;
          final inc = r['inc'] as num, out = r['out'] as num;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text('Bonjour ${S.name}', style: Theme.of(c).textTheme.headlineSmall),
            const Text('Vue synthétique de votre atelier'),
            GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, childAspectRatio: 1.6, children: [
              metric('Clients', '${r['clients']}'),
              metric('Commandes en cours', '${r['orders']}'),
              metric('À valider', '${r['pending']}'),
              metric('En retard', '${r['late']}'),
              metric('Recettes', money(inc)),
              metric('Dépenses', money(out)),
              metric('Solde', money(inc - out)),
            ]),
            const Card(child: Padding(padding: EdgeInsets.all(12), child: Text('Circuit obligatoire : déclaration du couturier → validation du gestionnaire → paiement par la caissière.'))),
            const Text('Mode hors ligne : données conservées dans SQLite sur cet appareil.'),
          ]);
        },
      );
}

class InvestorDashboard extends StatelessWidget {
  const InvestorDashboard({super.key});
  Future<List<Map<String, Object?>>> load() => DB.i.q(
      "SELECT (SELECT COUNT(*) FROM clients) clients,(SELECT COUNT(*) FROM orders) orders,(SELECT COUNT(*) FROM users WHERE role='tailor' AND active=1) tailors,(SELECT COALESCE(SUM(amount),0) FROM cash WHERE kind='IN') income,(SELECT COALESCE(SUM(amount),0) FROM cash WHERE kind='OUT') expense,(SELECT COUNT(*) FROM production WHERE status='A_VALIDER') waiting,(SELECT COALESCE(SUM(p.accepted*i.cost),0)-(SELECT COALESCE(SUM(amount),0) FROM payments) FROM production p JOIN items i ON i.id=p.item_id WHERE p.status='VALIDE') owed");

  @override
  Widget build(BuildContext c) => FutureBuilder(
        future: load(),
        builder: (c, s) {
          if (!s.hasData) return loading();
          final r = s.data!.first;
          final inc = r['income'] as num, out = r['expense'] as num;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text('Espace investisseur', style: Theme.of(c).textTheme.headlineSmall),
            const Text('Vue de contrôle et de performance — consultation uniquement.'),
            GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, childAspectRatio: 1.6, children: [
              metric('Clients', '${r['clients']}'),
              metric('Commandes', '${r['orders']}'),
              metric('Couturiers actifs', '${r['tailors']}'),
              metric('À valider', '${r['waiting']}'),
              metric('Encaissements', money(inc)),
              metric('Décaissements', money(out)),
              metric('Solde net', money(inc - out)),
              metric('Dû aux couturiers', money(r['owed'] as num)),
            ]),
            const Card(child: Padding(padding: EdgeInsets.all(12), child: Text('L’investisseur consulte les indicateurs et le journal. Il ne modifie ni les commandes, ni les validations, ni les paiements depuis cet espace.'))),
          ]);
        },
      );
}

class AuditPage extends StatelessWidget {
  const AuditPage({super.key});
  Future<List<Map<String, Object?>>> load() => DB.i.q('SELECT a.*,u.name username FROM audit a LEFT JOIN users u ON u.id=a.user_id ORDER BY a.created DESC LIMIT 300');

  @override
  Widget build(BuildContext c) => listOf(
        load(),
        'Aucune opération enregistrée.',
        (r) {
          final created = '${r['created'] ?? ''}';
          return ListTile(
            leading: const Icon(Icons.history),
            title: Text('${r['action']} • ${r['entity']}'),
            subtitle: Text('${r['username'] ?? 'Utilisateur'} — ${r['details']}'),
            trailing: Text(created.length >= 16 ? created.substring(0, 16).replaceFirst('T', ' ') : created, style: const TextStyle(fontSize: 10)),
          );
        },
      );
}

// ---------- Gestionnaire ----------

class TariffsPage extends StatefulWidget {
  const TariffsPage({super.key});
  @override
  State<TariffsPage> createState() => _TariffsPageState();
}

class _TariffsPageState extends State<TariffsPage> {
  Future<List<Map<String, Object?>>> load() => DB.i.q(
      "SELECT u.id tailor_id,u.name tailor,g.id garment_id,g.name garment,t.cost FROM users u CROSS JOIN garments g LEFT JOIN tariffs t ON t.tailor=u.id AND t.garment=g.id WHERE u.role='tailor' AND u.active=1 AND g.active=1 ORDER BY u.name,g.name");

  Future<void> edit(Map<String, Object?> r) async {
    final v = TextEditingController(text: r['cost'] == null ? '' : '${(r['cost'] as num).round()}');
    await dialog(context, 'Tarif de couture', Column(mainAxisSize: MainAxisSize.min, children: [
      Text('${r['tailor']} • ${r['garment']}'),
      const SizedBox(height: 8),
      input(v, 'Coût unitaire FCFA', number: true),
    ]), [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(
        onPressed: () async {
          final n = parseAmount(v.text);
          if (n == null) return toast(context, 'Montant invalide.');
          if (await guard(context, () => DB.i.setTariff(r['tailor_id'] as String, r['garment_id'] as String, n)) && mounted) {
            Navigator.pop(context);
            setState(() {});
          }
        },
        child: const Text('Enregistrer'),
      ),
    ]);
  }

  @override
  Widget build(BuildContext c) => listOf(
        load(),
        'Aucun couturier actif. Créez un compte couturier depuis l\'espace investisseur.',
        (r) => ListTile(
          title: Text('${r['tailor']} • ${r['garment']}'),
          subtitle: Text(r['cost'] == null ? 'Tarif non défini' : money(r['cost'] as num), style: TextStyle(color: r['cost'] == null ? Colors.orange : null)),
          trailing: IconButton(icon: const Icon(Icons.edit), onPressed: () => edit(r)),
        ),
      );
}

class ClientsPage extends StatefulWidget {
  const ClientsPage({super.key});
  @override
  State<ClientsPage> createState() => _ClientsPageState();
}

class _ClientsPageState extends State<ClientsPage> {
  String search = '';
  Future<List<Map<String, Object?>>> load() => DB.i.q('SELECT * FROM clients WHERE name LIKE ? OR phone LIKE ? ORDER BY name', ['%$search%', '%$search%']);

  Future<void> add() async {
    final n = TextEditingController(), p = TextEditingController(), note = TextEditingController();
    final ms = {for (final x in measureFields) x: TextEditingController()};
    await dialog(context, 'Nouveau client', Column(children: [
      input(n, 'Nom complet'),
      input(p, 'Téléphone'),
      input(note, 'Observations'),
      const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Mensurations principales et complémentaires (cm)')),
      ...ms.entries.map((e) => input(e.value, e.key, number: true, decimal: true)),
    ]), [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(
        onPressed: () async {
          final ok = await guard(
              context,
              () => DB.i.createClient(
                    name: n.text,
                    phone: p.text,
                    notes: note.text,
                    measures: {for (final e in ms.entries) e.key: e.value.text},
                  ));
          if (ok && mounted) {
            Navigator.pop(context);
            setState(() {});
          }
        },
        child: const Text('Enregistrer'),
      ),
    ]);
  }

  @override
  Widget build(BuildContext c) => Scaffold(
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Rechercher (nom ou téléphone)', border: OutlineInputBorder(), isDense: true),
              onChanged: (v) => setState(() => search = v.trim()),
            ),
          ),
          Expanded(
            child: listOf(
              load(),
              search.isEmpty ? 'Aucun client. Ajoutez-en un avec le bouton « Client ».' : 'Aucun résultat.',
              (r) => ListTile(leading: const Icon(Icons.person), title: Text('${r['name']}'), subtitle: Text('${r['phone'] ?? ''}'), onTap: () => showMeasures(c, r)),
            ),
          ),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: add, icon: const Icon(Icons.add), label: const Text('Client')),
      );
}

Future<void> showGarmentMeasures(BuildContext c, String clientName, String? measuresJson, String garment) async {
  final selected = measuresFor(measuresJson, garment);
  await dialog(
    c,
    'Mesures • $garment • $clientName',
    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ...selected.entries.map((e) => Text('${e.key} : ${e.value} cm')),
      if (selected.isEmpty) const Text('Aucune mesure renseignée pour ce vêtement.'),
    ]),
    [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fermer'))],
  );
}

Future<void> showMeasures(BuildContext c, Map<String, Object?> r) async {
  final m = (jsonDecode((r['measures'] as String?) ?? '{}') as Map<String, dynamic>)..removeWhere((k, v) => '$v'.trim().isEmpty);
  await dialog(
    c,
    'Mesures • ${r['name']}',
    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Téléphone : ${(r['phone'] as String?)?.isNotEmpty == true ? r['phone'] : '-'}'),
      const Divider(),
      ...m.entries.map((e) => Text('${e.key} : ${e.value} cm')),
      if (m.isEmpty) const Text('Aucune mesure renseignée.'),
      const Divider(),
      Text('Notes : ${r['notes'] ?? ''}'),
    ]),
    [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fermer'))],
  );
}

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key});
  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  Future<List<Map<String, Object?>>> load() => DB.i.q(
      'SELECT o.*,c.name client,g.name garment,u.name tailor,i.qty,p.status pstatus FROM orders o JOIN clients c ON c.id=o.client LEFT JOIN items i ON i.order_id=o.id LEFT JOIN garments g ON g.id=i.garment LEFT JOIN users u ON u.id=i.tailor LEFT JOIN production p ON p.item_id=i.id ORDER BY o.created DESC');

  Future<void> create() async {
    final clients = await DB.i.q('SELECT * FROM clients ORDER BY name');
    final garments = await DB.i.q('SELECT * FROM garments WHERE active=1 ORDER BY name');
    final tailors = await DB.i.q("SELECT * FROM users WHERE role='tailor' AND active=1 ORDER BY name");
    if (!mounted) return;
    if (clients.isEmpty || tailors.isEmpty || garments.isEmpty) {
      return toast(context, 'Créer un client et un compte couturier avant de continuer.');
    }
    String cl = clients.first['id'] as String, g = garments.first['id'] as String, t = tailors.first['id'] as String;
    final qty = TextEditingController(text: '1');
    final due = TextEditingController(text: DateFormat('yyyy-MM-dd').format(DateTime.now().add(const Duration(days: 7))));
    final note = TextEditingController();
    DropdownMenuItem<String> item(Map<String, Object?> r) => DropdownMenuItem(value: r['id'] as String, child: Text(r['name'] as String, overflow: TextOverflow.ellipsis));
    await showDialog(
      context: context,
      builder: (x) => StatefulBuilder(
        builder: (x, sd) => AlertDialog(
          title: const Text('Commande et affectation'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(isExpanded: true, initialValue: cl, decoration: const InputDecoration(labelText: 'Client'), items: clients.map(item).toList(), onChanged: (v) => sd(() => cl = v!)),
              DropdownButtonFormField<String>(isExpanded: true, initialValue: g, decoration: const InputDecoration(labelText: 'Vêtement'), items: garments.map(item).toList(), onChanged: (v) => sd(() => g = v!)),
              DropdownButtonFormField<String>(isExpanded: true, initialValue: t, decoration: const InputDecoration(labelText: 'Couturier'), items: tailors.map(item).toList(), onChanged: (v) => sd(() => t = v!)),
              const SizedBox(height: 8),
              input(qty, 'Quantité', number: true),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  controller: due,
                  readOnly: true,
                  decoration: const InputDecoration(labelText: 'Date limite', border: OutlineInputBorder(), isDense: true, suffixIcon: Icon(Icons.calendar_month)),
                  onTap: () async {
                    final d = await showDatePicker(context: x, initialDate: DateTime.tryParse(due.text) ?? DateTime.now(), firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 365)));
                    if (d != null) due.text = DateFormat('yyyy-MM-dd').format(d);
                  },
                ),
              ),
              input(note, 'Instructions'),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(x), child: const Text('Annuler')),
            FilledButton(
              onPressed: () async {
                final n = int.tryParse(qty.text.trim()) ?? 0;
                final ok = await guard(context, () => DB.i.createOrder(client: cl, garment: g, tailor: t, qty: n, due: due.text, note: note.text));
                if (ok && x.mounted) Navigator.pop(x);
                if (ok && mounted) setState(() {});
              },
              child: const Text('Affecter'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext c) => Scaffold(
        body: listOf(
          load(),
          'Aucune commande. Créez-en une avec « Créer / affecter ».',
          (r) {
            final late = r['status'] == 'EN_COURS' && '${r['due']}'.compareTo(DateFormat('yyyy-MM-dd').format(DateTime.now())) < 0;
            return ListTile(
              leading: Icon(r['status'] == 'TERMINEE' ? Icons.check_circle : Icons.assignment, color: r['status'] == 'TERMINEE' ? Colors.green : (late ? Colors.red : null)),
              title: Text('${r['client']} • ${r['qty'] ?? ''} ${r['garment'] ?? ''}'),
              subtitle: Text('${r['tailor'] ?? ''} • Échéance ${r['due']}${late ? ' (en retard)' : ''} • ${statusLabel(r['pstatus'] ?? r['status'])}'),
            );
          },
        ),
        floatingActionButton: FloatingActionButton.extended(onPressed: create, icon: const Icon(Icons.add), label: const Text('Créer / affecter')),
      );
}

class ValidatePage extends StatefulWidget {
  const ValidatePage({super.key});
  @override
  State<ValidatePage> createState() => _ValidatePageState();
}

class _ValidatePageState extends State<ValidatePage> {
  Future<List<Map<String, Object?>>> load() => DB.i.q(
      "SELECT p.*,i.qty,g.name garment,c.name client,u.name tailor FROM production p JOIN items i ON i.id=p.item_id JOIN garments g ON g.id=i.garment JOIN orders o ON o.id=i.order_id JOIN clients c ON c.id=o.client JOIN users u ON u.id=p.tailor WHERE p.status='A_VALIDER' ORDER BY p.declared_at");

  Future<void> validate(Map<String, Object?> r) async {
    final q = TextEditingController(text: '${r['declared']}');
    final reason = TextEditingController();
    final id = r['id'] as String;
    Future<void> done(Future<void> Function() f) async {
      if (await guard(context, f) && mounted) {
        Navigator.pop(context);
        setState(() {});
      }
    }

    await dialog(context, 'Contrôle de production', Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${r['client']} • ${r['garment']}'),
      Text('Couturier : ${r['tailor']}'),
      Text('Commandé : ${r['qty']} • Déclaré : ${r['declared']}'),
      const SizedBox(height: 8),
      input(q, 'Quantité acceptée', number: true),
      input(reason, 'Motif si à reprendre'),
    ]), [
      TextButton(onPressed: () => done(() => DB.i.reject(id, reason.text.trim())), child: const Text('À reprendre')),
      FilledButton(onPressed: () => done(() => DB.i.validate(id, int.tryParse(q.text.trim()) ?? -1)), child: const Text('Valider')),
    ]);
  }

  @override
  Widget build(BuildContext c) => listOf(
        load(),
        'Aucune production en attente de validation.',
        (r) => ListTile(
          title: Text('${r['client']} • ${r['garment']}'),
          subtitle: Text('${r['tailor']} • quantité déclarée ${r['declared']} / ${r['qty']}'),
          trailing: FilledButton(onPressed: () => validate(r), child: const Text('Contrôler')),
        ),
      );
}

// ---------- Couturier ----------

class TailorPage extends StatefulWidget {
  const TailorPage({super.key});
  @override
  State<TailorPage> createState() => _TailorPageState();
}

class _TailorPageState extends State<TailorPage> {
  Future<List<Map<String, Object?>>> load() => DB.i.q(
      "SELECT p.*,i.qty,g.name garment,c.name client,i.measures_snapshot measures,o.due,o.note instructions FROM production p JOIN items i ON i.id=p.item_id JOIN garments g ON g.id=i.garment JOIN orders o ON o.id=i.order_id JOIN clients c ON c.id=o.client WHERE p.tailor=? ORDER BY p.status='VALIDE',o.due",
      [S.id]);

  Future<void> declare(Map<String, Object?> r) async {
    final q = TextEditingController(text: '${r['qty']}');
    await dialog(context, 'Déclarer la production', Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${r['client']} • ${r['garment']}'),
      Text('Quantité commandée : ${r['qty']}'),
      if ((r['note'] as String?)?.isNotEmpty == true) Text('Motif du rejet : ${r['note']}', style: const TextStyle(color: Colors.red)),
      const SizedBox(height: 8),
      input(q, 'Quantité cousue', number: true),
    ]), [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(
        onPressed: () async {
          if (await guard(context, () => DB.i.declare(r['id'] as String, int.tryParse(q.text.trim()) ?? -1)) && mounted) {
            Navigator.pop(context);
            setState(() {});
          }
        },
        child: const Text('Soumettre'),
      ),
    ]);
  }

  @override
  Widget build(BuildContext c) => listOf(
        load(),
        'Aucun travail affecté pour le moment.',
        (r) => Card(
          child: ListTile(
            title: Text('${r['client']} • ${r['garment']}'),
            subtitle: Text([
              'Échéance ${r['due']} • Demandé ${r['qty']} • Déclaré ${r['declared']}',
              statusLabel(r['status']),
              if ((r['instructions'] as String?)?.isNotEmpty == true) 'Instructions : ${r['instructions']}',
            ].join('\n')),
            isThreeLine: true,
            onTap: () => showGarmentMeasures(c, '${r['client']}', r['measures'] as String?, r['garment'] as String),
            trailing: r['status'] == 'VALIDE'
                ? const Icon(Icons.check_circle, color: Colors.green)
                : IconButton(tooltip: 'Déclarer', icon: const Icon(Icons.task_alt), onPressed: () => declare(r)),
          ),
        ),
      );
}

class MyPaymentsPage extends StatelessWidget {
  const MyPaymentsPage({super.key});
  Future<List<Map<String, Object?>>> load() => DB.i.q(
      "SELECT p.id,p.accepted,i.cost,g.name garment,c.name client,(SELECT COALESCE(SUM(amount),0) FROM payments WHERE production=p.id) paid FROM production p JOIN items i ON i.id=p.item_id JOIN garments g ON g.id=i.garment JOIN orders o ON o.id=i.order_id JOIN clients c ON c.id=o.client WHERE p.tailor=? AND p.status='VALIDE' ORDER BY p.validated_at DESC",
      [S.id]);

  @override
  Widget build(BuildContext c) => listOf(load(), 'Aucun travail validé pour le moment.', (r) {
        final total = (r['accepted'] as num) * (r['cost'] as num), paid = r['paid'] as num;
        return ListTile(
          leading: Icon(paid >= total ? Icons.check_circle : Icons.hourglass_bottom, color: paid >= total ? Colors.green : Colors.orange),
          title: Text('${r['client']} • ${r['garment']}'),
          subtitle: Text('Accepté ${r['accepted']} × ${money(r['cost'] as num)} = ${money(total)}\nPayé ${money(paid)} • Reste ${money(total - paid)}'),
          isThreeLine: true,
        );
      });
}

// ---------- Caissière ----------

class CashierPage extends StatefulWidget {
  const CashierPage({super.key});
  @override
  State<CashierPage> createState() => _CashierPageState();
}

class _CashierPageState extends State<CashierPage> {
  Future<List<Map<String, Object?>>> load() async {
    final rows = await DB.i.q(
        "SELECT p.id pid,p.accepted,u.name tailor,g.name garment,c.name client,i.cost,(SELECT COALESCE(SUM(amount),0) FROM payments WHERE production=p.id) paid FROM production p JOIN items i ON i.id=p.item_id JOIN garments g ON g.id=i.garment JOIN users u ON u.id=p.tailor JOIN orders o ON o.id=i.order_id JOIN clients c ON c.id=o.client WHERE p.status='VALIDE' ORDER BY p.validated_at");
    return rows.where((r) => due(r) > 0.001).toList();
  }

  static double due(Map<String, Object?> r) => ((r['accepted'] as num) * (r['cost'] as num) - (r['paid'] as num)).toDouble();

  Future<void> pay(Map<String, Object?> r) async {
    final d = due(r);
    final a = TextEditingController(text: d.toStringAsFixed(0)), ref = TextEditingController();
    String method = 'CASH';
    await showDialog(
      context: context,
      builder: (x) => StatefulBuilder(
        builder: (x, sd) => AlertDialog(
          title: const Text('Paiement couturier'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r['tailor']} • ${r['garment']}'),
              Text('Reste dû : ${money(d)}', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              input(a, 'Montant payé', number: true),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(labelText: 'Mode de paiement'),
                items: const [DropdownMenuItem(value: 'CASH', child: Text('Espèces')), DropdownMenuItem(value: 'MOBILE_MONEY', child: Text('Mobile Money'))],
                onChanged: (v) => sd(() => method = v!),
              ),
              const SizedBox(height: 8),
              input(ref, method == 'MOBILE_MONEY' ? 'Référence transaction (obligatoire)' : 'Référence transaction'),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(x), child: const Text('Annuler')),
            FilledButton(
              onPressed: () async {
                final n = parseAmount(a.text) ?? 0;
                final ok = await guard(context, () => DB.i.pay(r['pid'] as String, n, method, ref.text));
                if (ok && x.mounted) Navigator.pop(x);
                if (ok && mounted) {
                  setState(() {});
                  toast(context, 'Paiement de ${money(n)} enregistré.');
                }
              },
              child: const Text('Confirmer'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext c) => listOf(
        load(),
        'Aucun couturier à payer. Les travaux apparaissent ici après validation par le gestionnaire.',
        (r) => ListTile(
          title: Text('${r['tailor']} • ${r['garment']}'),
          subtitle: Text('${r['client']} • Accepté ${r['accepted']} • Tarif ${money(r['cost'] as num)}\nDéjà payé ${money(r['paid'] as num)} • Reste ${money(due(r))}'),
          isThreeLine: true,
          trailing: IconButton(tooltip: 'Payer', onPressed: () => pay(r), icon: const Icon(Icons.payments)),
        ),
      );
}

class FinancePage extends StatefulWidget {
  const FinancePage({super.key, this.readOnly = false});
  final bool readOnly;
  @override
  State<FinancePage> createState() => _FinancePageState();
}

class _FinancePageState extends State<FinancePage> {
  Future<List<Map<String, Object?>>> load() => DB.i.q('SELECT * FROM cash ORDER BY created DESC');

  Future<void> entry(String kind) async {
    final a = TextEditingController(), d = TextEditingController();
    final cats = kind == 'IN'
        ? ['Avance client', 'Solde client', 'Vente prêt-à-porter', 'Apport investisseur', 'Autres recettes']
        : ['Loyer', 'Électricité', 'Entretien', 'Fournitures', 'Transport', 'Autres'];
    String cat = cats.first, method = 'CASH';
    await showDialog(
      context: context,
      builder: (x) => StatefulBuilder(
        builder: (x, sd) => AlertDialog(
          title: Text(kind == 'IN' ? 'Nouvelle recette' : 'Nouvelle dépense'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              input(a, 'Montant FCFA', number: true),
              input(d, 'Motif'),
              DropdownButtonFormField<String>(initialValue: cat, decoration: const InputDecoration(labelText: 'Catégorie'), items: cats.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(), onChanged: (v) => sd(() => cat = v!)),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(labelText: 'Mode'),
                items: const [DropdownMenuItem(value: 'CASH', child: Text('Espèces')), DropdownMenuItem(value: 'MOBILE_MONEY', child: Text('Mobile Money'))],
                onChanged: (v) => sd(() => method = v!),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(x), child: const Text('Annuler')),
            FilledButton(
              onPressed: () async {
                final n = parseAmount(a.text) ?? 0;
                final ok = await guard(context, () => DB.i.addCash(kind: kind, category: cat, amount: n, description: d.text, method: method));
                if (ok && x.mounted) Navigator.pop(x);
                if (ok && mounted) setState(() {});
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext c) => Scaffold(
        body: Column(children: [
          FutureBuilder(
            future: DB.i.totals(),
            builder: (c, s) => s.hasData
                ? Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(children: [
                      Expanded(child: metric('Recettes', money(s.data!['in']!))),
                      Expanded(child: metric('Dépenses', money(s.data!['out']!))),
                      Expanded(child: metric('Solde', money(s.data!['balance']!))),
                    ]),
                  )
                : const SizedBox.shrink(),
          ),
          Expanded(
            child: listOf(load(), 'Aucun mouvement de caisse.', (r) {
              final inc = r['kind'] == 'IN';
              final created = '${r['created'] ?? ''}';
              return ListTile(
                leading: Icon(inc ? Icons.arrow_downward : Icons.arrow_upward, color: inc ? Colors.green : Colors.red),
                title: Text('${r['category']} • ${inc ? '+' : '−'}${money(r['amount'] as num)}'),
                subtitle: Text('${r['description'] ?? ''} • ${r['method'] == 'MOBILE_MONEY' ? 'Mobile Money' : 'Espèces'} • ${created.length >= 16 ? created.substring(0, 16).replaceFirst('T', ' ') : created}'),
              );
            }),
          ),
        ]),
        floatingActionButton: widget.readOnly
            ? null
            : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                FloatingActionButton.extended(heroTag: 'in', onPressed: () => entry('IN'), icon: const Icon(Icons.add), label: const Text('Recette')),
                const SizedBox(height: 12),
                FloatingActionButton.extended(heroTag: 'out', onPressed: () => entry('OUT'), icon: const Icon(Icons.remove), label: const Text('Dépense')),
              ]),
      );
}

// ---------- Équipe (investisseur) ----------

class UsersPage extends StatefulWidget {
  const UsersPage({super.key});
  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  Future<List<Map<String, Object?>>> load() => DB.i.q('SELECT * FROM users ORDER BY active DESC,role,name');

  Future<void> add() async {
    final n = TextEditingController(), pin = TextEditingController();
    String role = 'tailor';
    await showDialog(
      context: context,
      builder: (x) => StatefulBuilder(
        builder: (x, sd) => AlertDialog(
          title: const Text('Créer un utilisateur'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              input(n, 'Nom'),
              input(pin, 'PIN (4 à 6 chiffres)', number: true, obscure: true),
              DropdownButtonFormField<String>(
                initialValue: role,
                decoration: const InputDecoration(labelText: 'Rôle'),
                items: const [
                  DropdownMenuItem(value: 'manager', child: Text('Gestionnaire')),
                  DropdownMenuItem(value: 'cashier', child: Text('Caissière')),
                  DropdownMenuItem(value: 'tailor', child: Text('Couturier')),
                ],
                onChanged: (v) => sd(() => role = v!),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(x), child: const Text('Annuler')),
            FilledButton(
              onPressed: () async {
                final ok = await guard(context, () => DB.i.createUser(n.text, role, pin.text));
                if (ok && x.mounted) Navigator.pop(x);
                if (ok && mounted) setState(() {});
              },
              child: const Text('Créer'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> manage(Map<String, Object?> r) async {
    final pin = TextEditingController();
    final active = r['active'] == 1;
    final id = r['id'] as String;
    await dialog(context, '${r['name']} • ${roleLabel(r['role'])}', Column(mainAxisSize: MainAxisSize.min, children: [
      input(pin, 'Nouveau PIN (4 à 6 chiffres)', number: true, obscure: true),
    ]), [
      if (id != S.id)
        TextButton(
          onPressed: () async {
            if (await guard(context, () => DB.i.setUserActive(id, !active)) && mounted) {
              Navigator.pop(context);
              setState(() {});
            }
          },
          child: Text(active ? 'Désactiver' : 'Réactiver'),
        ),
      FilledButton(
        onPressed: () async {
          if (await guard(context, () => DB.i.changePin(id, pin.text.trim())) && mounted) {
            Navigator.pop(context);
            toast(context, 'PIN modifié.');
          }
        },
        child: const Text('Changer le PIN'),
      ),
    ]);
  }

  @override
  Widget build(BuildContext c) => Scaffold(
        body: listOf(
          load(),
          'Aucun utilisateur.',
          (r) => ListTile(
            leading: Icon(Icons.person, color: r['active'] == 1 ? null : Colors.grey),
            title: Text('${r['name']}', style: TextStyle(color: r['active'] == 1 ? null : Colors.grey)),
            subtitle: Text('${roleLabel(r['role'])}${r['active'] == 1 ? '' : ' • désactivé'}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => manage(r),
          ),
        ),
        floatingActionButton: FloatingActionButton(onPressed: add, child: const Icon(Icons.add)),
      );
}
