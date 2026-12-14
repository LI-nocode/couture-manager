import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'auth.dart';
import 'data.dart';
import 'firebase_options.dart';

final messengerKey = GlobalKey<ScaffoldMessengerState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (DefaultFirebaseOptions.configured) {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    DB.i.fs = FirebaseFirestore.instance;
    // Données gardées sur l'appareil : l'application fonctionne sans réseau et se synchronise ensuite.
    DB.i.fs.settings = const Settings(persistenceEnabled: true, cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED);
    DB.i.onSyncError = (m) => messengerKey.currentState?.showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 8)));
  }
  runApp(App(home: DefaultFirebaseOptions.configured ? const Start() : const NotConfigured()));
}

class App extends StatelessWidget {
  const App({super.key, required this.home});
  final Widget home;
  @override
  Widget build(BuildContext c) => MaterialApp(
        title: 'COUTURE MANAGER',
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: messengerKey,
        locale: const Locale('fr', 'FR'),
        supportedLocales: const [Locale('fr', 'FR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff145c50)), useMaterial3: true),
        home: home,
      );
}

class NotConfigured extends StatelessWidget {
  const NotConfigured({super.key});
  @override
  Widget build(BuildContext c) => const Scaffold(
      body: Center(
          child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('Firebase n\'est pas encore configuré.\nRenseignez lib/firebase_options.dart puis recompilez.', textAlign: TextAlign.center))));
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

Widget metric(String title, String value, {Color? color}) => Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 6),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: color))),
        ]),
      ),
    );

Widget metricGrid(List<Widget> children) =>
    GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, childAspectRatio: 1.9, children: children);

Widget loading() => const Center(child: CircularProgressIndicator());
Widget empty(String s) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey))));

const struck = TextStyle(decoration: TextDecoration.lineThrough, color: Colors.grey);

Future<void> dialog(BuildContext c, String title, Widget body, List<Widget> actions) =>
    showDialog<void>(context: c, builder: (x) => AlertDialog(title: Text(title), content: SingleChildScrollView(child: body), actions: actions));

void toast(BuildContext c, String msg) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(msg)));

/// Exécute une action ; affiche le message si elle échoue. Renvoie true si elle réussit.
Future<bool> guard(BuildContext c, Future<void> Function() f) async {
  try {
    await f();
    return true;
  } catch (e) {
    if (c.mounted) toast(c, Auth.message(e));
    return false;
  }
}

/// Demande confirmation et motif avant une suppression. Renvoie le motif, ou null si abandon.
Future<String?> askReason(BuildContext c, String title, String what) async {
  final r = TextEditingController();
  String? result;
  await dialog(c, title, Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(what),
    const SizedBox(height: 8),
    const Text('L\'opération sera retirée des totaux mais restera visible dans le journal.', style: TextStyle(color: Colors.grey)),
    const SizedBox(height: 8),
    input(r, 'Motif (ex. : saisie en double)'),
  ]), [
    TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
    FilledButton(
      style: FilledButton.styleFrom(backgroundColor: Colors.red),
      onPressed: () {
        if (r.text.trim().isEmpty) return toast(c, 'Indiquez le motif.');
        result = r.text.trim();
        Navigator.pop(c);
      },
      child: const Text('Supprimer'),
    ),
  ]);
  return result;
}

/// Liste en temps réel : se met à jour dès qu'un autre téléphone modifie les données.
Widget streamList(Stream<QuerySnapshot<Doc>> stream, String emptyText, Widget Function(Doc) item,
        {bool Function(Doc)? where, int Function(Doc, Doc)? sort, Widget? header}) =>
    StreamBuilder<QuerySnapshot<Doc>>(
      stream: stream,
      builder: (c, s) {
        if (s.hasError) return empty(Auth.message(s.error!));
        if (!s.hasData) return loading();
        var rows = DB.docs(s.data!);
        if (where != null) rows = rows.where(where).toList();
        if (sort != null) rows.sort(sort);
        return ListView(padding: const EdgeInsets.only(bottom: 96), children: [
          if (header != null) header,
          if (rows.isEmpty) empty(emptyText),
          ...rows.map(item),
        ]);
      },
    );

/// Choix de période : raccourcis + calendrier.
class PeriodBar extends StatelessWidget {
  const PeriodBar({super.key, required this.value, required this.onChanged});
  final Period value;
  final ValueChanged<Period> onChanged;

  @override
  Widget build(BuildContext c) {
    final presets = {
      "Aujourd'hui": Period.today(),
      '7 jours': Period.lastDays(7),
      'Ce mois': Period.thisMonth(),
      'Tout': Period.all,
    };
    final selected = presets.entries.where((e) => e.value.label == value.label).map((e) => e.key).firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final e in presets.entries)
              Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(e.key), selected: selected == e.key, onSelected: (_) => onChanged(e.value))),
            ActionChip(
              avatar: const Icon(Icons.date_range, size: 18),
              label: const Text('Période…'),
              onPressed: () async {
                final now = DateTime.now();
                final r = await showDateRangePicker(
                  context: c,
                  firstDate: DateTime(2024),
                  lastDate: DateTime(now.year + 1, 12, 31),
                  initialDateRange: value.from != null && value.to != null ? DateTimeRange(start: value.from!, end: value.to!) : null,
                  helpText: 'Choisir la période',
                );
                if (r != null) onChanged(Period(r.start, r.end));
              },
            ),
          ]),
        ),
        Padding(padding: const EdgeInsets.only(left: 4, top: 2), child: Text(value.label, style: const TextStyle(fontWeight: FontWeight.bold))),
      ]),
    );
  }
}

// ---------- Démarrage, installation et connexion ----------

class Start extends StatefulWidget {
  const Start({super.key});
  @override
  State<Start> createState() => _StartState();
}

class _StartState extends State<Start> {
  @override
  void initState() {
    super.initState();
    go();
  }

  Future<void> go() async {
    final ok = await Auth.restore();
    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ok ? const Shell() : const Login()));
  }

  @override
  Widget build(BuildContext c) => Scaffold(body: loading());
}

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  bool? setupDone;
  bool busy = false;
  String error = '';
  final login = TextEditingController(), pin = TextEditingController(), name = TextEditingController(), pin2 = TextEditingController();

  @override
  void initState() {
    super.initState();
    check();
  }

  Future<void> check() async {
    setState(() => error = '');
    try {
      final d = await DB.i.isSetupDone();
      if (mounted) setState(() => setupDone = d);
    } catch (e) {
      if (mounted) setState(() => error = 'Connexion internet nécessaire pour la première connexion.\n${Auth.message(e)}');
    }
  }

  Future<void> submit() async {
    setState(() {
      busy = true;
      error = '';
    });
    try {
      if (setupDone == false) {
        if (pin.text != pin2.text) throw BusinessError('Les deux PIN ne sont pas identiques.');
        await Auth.setup(name.text, login.text.trim().toLowerCase(), pin.text);
      } else {
        await Auth.signIn(login.text, pin.text);
      }
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const Shell()));
    } catch (e) {
      if (mounted) setState(() => error = Auth.message(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final first = setupDone == false;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(Icons.content_cut, size: 64),
                  const Text('COUTURE MANAGER', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 24),
                  if (setupDone == null && error.isEmpty) loading(),
                  if (setupDone == null && error.isNotEmpty) ...[
                    Text(error, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                    TextButton(onPressed: check, child: const Text('Réessayer')),
                  ],
                  if (setupDone != null) ...[
                    if (first) ...[
                      const Text('Première installation : créez le compte administrateur.', textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      input(name, 'Votre nom'),
                    ],
                    input(login, 'Identifiant', key: const Key('login-id')),
                    input(pin, 'PIN', number: true, obscure: true, key: const Key('login-pin')),
                    if (first) input(pin2, 'Confirmer le PIN', number: true, obscure: true),
                    Text(error, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                    const SizedBox(height: 8),
                    FilledButton(
                      key: const Key('login-go'),
                      onPressed: busy ? null : submit,
                      child: Text(busy ? 'Patientez…' : (first ? 'Créer le compte administrateur' : 'Connexion')),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int index = 0;

  Future<void> changePin() async {
    final old = TextEditingController(), pin = TextEditingController(), pin2 = TextEditingController();
    await dialog(context, 'Changer mon PIN', Column(mainAxisSize: MainAxisSize.min, children: [
      input(old, 'PIN actuel', number: true, obscure: true),
      input(pin, 'Nouveau PIN (4 à 6 chiffres)', number: true, obscure: true),
      input(pin2, 'Confirmer le nouveau PIN', number: true, obscure: true),
    ]), [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(
        onPressed: () async {
          if (pin.text != pin2.text) return toast(context, 'Les deux PIN ne sont pas identiques.');
          if (await guard(context, () => Auth.changeMyPin(old.text, pin.text)) && mounted) {
            Navigator.pop(context);
            toast(context, 'PIN modifié.');
          }
        },
        child: const Text('Enregistrer'),
      ),
    ]);
  }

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
        add(const BilanPage(), 'Bilan', Icons.insights);
        add(const OrdersPage(), 'Commandes', Icons.assignment);
        add(const ClientsPage(), 'Clients', Icons.person);
        add(const FinancePage(), 'Finances', Icons.account_balance_wallet);
        add(const AuditPage(), 'Journal', Icons.history);
        add(const UsersPage(), 'Équipe', Icons.people);
      case 'manager':
        add(const Dashboard(), 'Accueil', Icons.dashboard);
        add(const ClientsPage(), 'Clients', Icons.person);
        add(const OrdersPage(), 'Commandes', Icons.assignment);
        add(const ValidatePage(), 'Validation', Icons.fact_check);
        add(const TariffsPage(), 'Tarifs', Icons.price_change);
      case 'cashier':
        add(const CashierPage(), 'Paiements', Icons.point_of_sale);
        add(const FinancePage(), 'Caisse', Icons.account_balance_wallet);
    }
    if (pages.isEmpty) add(empty('Rôle inconnu'), 'Accueil', Icons.home);
    if (index >= pages.length) index = 0;

    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          const Text('COUTURE MANAGER'),
          Text('${S.name} • ${roleLabel(S.role)}', style: const TextStyle(fontSize: 11)),
        ]),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Compte',
            icon: const Icon(Icons.account_circle),
            onSelected: (v) async {
              if (v == 'pin') return changePin();
              await Auth.signOut();
              if (c.mounted) Navigator.pushReplacement(c, MaterialPageRoute(builder: (_) => const Login()));
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'pin', child: Text('Changer mon PIN')),
              PopupMenuItem(value: 'logout', child: Text('Déconnexion')),
            ],
          ),
        ],
      ),
      body: pages[index],
      bottomNavigationBar: pages.length < 2
          ? null
          : NavigationBar(
              selectedIndex: index,
              labelBehavior: pages.length > 5 ? NavigationDestinationLabelBehavior.onlyShowSelected : null,
              onDestinationSelected: (v) => setState(() => index = v),
              destinations: List.generate(labels.length, (i) => NavigationDestination(icon: Icon(icons[i]), label: labels[i])),
            ),
    );
  }
}

// ---------- Tableaux de bord ----------

class Dashboard extends StatelessWidget {
  const Dashboard({super.key});

  Future<Map<String, Object>> load() async {
    final today = dayIso(DateTime.now());
    final clients = (await DB.i.list(DB.i.col('clients'))).where((x) => !cancelled(x)).length;
    final open = (await DB.i.list(DB.i.col('orders').where('status', isEqualTo: 'EN_COURS'))).where((x) => !cancelled(x)).toList();
    final t = await DB.i.totals(Period.today());
    return {
      'clients': clients,
      'open': open.length,
      'pending': open.where((o) => o['pstatus'] == 'A_VALIDER').length,
      'late': open.where((o) => '${o['due']}'.compareTo(today) < 0).length,
      'in': t['in']!,
      'out': t['out']!,
    };
  }

  @override
  Widget build(BuildContext c) => FutureBuilder(
        future: load(),
        builder: (c, s) {
          if (s.hasError) return empty(Auth.message(s.error!));
          if (!s.hasData) return loading();
          final r = s.data!;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text('Bonjour ${S.name}', style: Theme.of(c).textTheme.headlineSmall),
            const Text('Vue synthétique de votre atelier'),
            metricGrid([
              metric('Clients', '${r['clients']}'),
              metric('Commandes en cours', '${r['open']}'),
              metric('À valider', '${r['pending']}'),
              metric('En retard', '${r['late']}', color: (r['late'] as int) > 0 ? Colors.red : null),
              metric("Recettes aujourd'hui", money(r['in'] as num)),
              metric("Dépenses aujourd'hui", money(r['out'] as num)),
            ]),
            const Card(child: Padding(padding: EdgeInsets.all(12), child: Text('Circuit obligatoire : déclaration du couturier → validation du gestionnaire → paiement par la caissière.'))),
            const Text('Données partagées en ligne entre tous les téléphones de l\'atelier ; l\'application continue de fonctionner sans réseau.'),
          ]);
        },
      );
}

class BilanPage extends StatefulWidget {
  const BilanPage({super.key});
  @override
  State<BilanPage> createState() => _BilanPageState();
}

class _BilanPageState extends State<BilanPage> {
  Period period = Period.thisMonth();
  late Future<Bilan> future = DB.i.bilan(period);

  void setPeriod(Period p) => setState(() {
        period = p;
        future = DB.i.bilan(p);
      });

  Widget categories(String title, Map<String, double> m) => m.isEmpty
      ? const SizedBox.shrink()
      : Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              txt(title, bold: true),
              ...m.entries.map((e) => Row(children: [Expanded(child: Text(e.key)), Text(money(e.value))])),
            ]),
          ),
        );

  @override
  Widget build(BuildContext c) => RefreshIndicator(
        onRefresh: () async => setPeriod(period),
        child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          PeriodBar(value: period, onChanged: setPeriod),
          FutureBuilder<Bilan>(
            future: future,
            builder: (c, s) {
              if (s.hasError) return empty(Auth.message(s.error!));
              if (!s.hasData) return Padding(padding: const EdgeInsets.all(32), child: loading());
              final b = s.data!;
              return Padding(
                padding: const EdgeInsets.all(8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  metricGrid([
                    metric('Recettes', money(b.income), color: Colors.green.shade700),
                    metric('Dépenses', money(b.expense), color: Colors.red.shade700),
                    metric('Solde', money(b.balance)),
                    metric('Payé aux couturiers', money(b.tailorPayments)),
                    metric('Commandes enregistrées', '${b.ordersCreated} (${b.piecesOrdered} pièces)'),
                    metric('Commandes validées', '${b.ordersValidated} (${b.piecesAccepted} pièces)'),
                    metric('Main-d\'œuvre validée', money(b.laborValidated)),
                    metric('Reste dû aux couturiers', money(b.owedNow), color: b.owedNow > 0 ? Colors.orange.shade800 : null),
                  ]),
                  categories('Recettes par catégorie', b.incomeByCategory),
                  categories('Dépenses par catégorie', b.expenseByCategory),
                  if (b.piecesByTailor.isNotEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          txt('Pièces acceptées par couturier', bold: true),
                          ...b.piecesByTailor.entries.map((e) => Row(children: [Expanded(child: Text(e.key)), Text('${e.value}')])),
                        ]),
                      ),
                    ),
                  if (b.ordersCancelled + b.cashCancelled > 0)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text('Annulations sur la période : ${b.ordersCancelled} commande(s), ${b.cashCancelled} mouvement(s) de caisse (non comptés).',
                          style: const TextStyle(color: Colors.grey)),
                    ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    icon: const Icon(Icons.copy),
                    label: const Text('Copier le bilan (pour WhatsApp, SMS…)'),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: b.asText()));
                      if (c.mounted) toast(c, 'Bilan copié.');
                    },
                  ),
                ]),
              );
            },
          ),
        ]),
      );
}

class AuditPage extends StatefulWidget {
  const AuditPage({super.key});
  @override
  State<AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends State<AuditPage> {
  Period period = Period.lastDays(7);

  @override
  Widget build(BuildContext c) => Column(children: [
        PeriodBar(value: period, onChanged: (p) => setState(() => period = p)),
        Expanded(
          child: streamList(
            DB.inPeriod(DB.i.col('audit'), 'created', period).limit(500).snapshots(),
            'Aucune opération sur cette période.',
            (r) => ListTile(
              dense: true,
              leading: Icon(r['action'] == 'DELETE' ? Icons.delete_outline : (r['action'] == 'UPDATE' ? Icons.edit_outlined : Icons.history),
                  color: r['action'] == 'DELETE' ? Colors.red : null),
              title: Text('${r['action']} • ${r['entity']}'),
              subtitle: Text('${r['userName'] ?? 'Utilisateur'} — ${r['details']}'),
              trailing: Text(shortDate(r['created']), style: const TextStyle(fontSize: 10)),
            ),
          ),
        ),
      ]);
}

// ---------- Clients ----------

class ClientsPage extends StatefulWidget {
  const ClientsPage({super.key});
  @override
  State<ClientsPage> createState() => _ClientsPageState();
}

class _ClientsPageState extends State<ClientsPage> {
  String search = '';

  Future<void> form([Doc? r]) async {
    final n = TextEditingController(text: r?['name'] ?? ''), p = TextEditingController(text: r?['phone'] ?? ''), note = TextEditingController(text: r?['notes'] ?? '');
    final old = (r?['measures'] as Map?) ?? {};
    final ms = {for (final x in measureFields) x: TextEditingController(text: '${old[x] ?? ''}')};
    await dialog(context, r == null ? 'Nouveau client' : 'Modifier le client', Column(children: [
      input(n, 'Nom complet'),
      input(p, 'Téléphone'),
      input(note, 'Observations'),
      const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Mensurations principales et complémentaires (cm)')),
      ...ms.entries.map((e) => input(e.value, e.key, number: true, decimal: true)),
    ]), [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(
        onPressed: () async {
          final m = {for (final e in ms.entries) e.key: e.value.text};
          final ok = await guard(
              context,
              () => r == null
                  ? DB.i.createClient(name: n.text, phone: p.text, notes: note.text, measures: m)
                  : DB.i.updateClient(r['id'], name: n.text, phone: p.text, notes: note.text, measures: m));
          if (ok && mounted) Navigator.pop(context);
        },
        child: const Text('Enregistrer'),
      ),
    ]);
  }

  Future<void> details(Doc r) async {
    final m = measuresFor(r['measures'] as Map?, '');
    await dialog(context, '${r['name']}', Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (cancelled(r)) Text('Supprimé : ${r['cancelReason']}', style: const TextStyle(color: Colors.red)),
      Text('Téléphone : ${'${r['phone'] ?? ''}'.isEmpty ? '-' : r['phone']}'),
      const Divider(),
      ...m.entries.map((e) => Text('${e.key} : ${e.value} cm')),
      if (m.isEmpty) const Text('Aucune mesure renseignée.'),
      const Divider(),
      Text('Notes : ${r['notes'] ?? ''}'),
    ]), [
      if (S.admin && !cancelled(r))
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          onPressed: () async {
            Navigator.pop(context);
            final reason = await askReason(context, 'Supprimer le client', '${r['name']}');
            if (reason != null && mounted) await guard(context, () => DB.i.cancelClient(r['id'], reason));
          },
          child: const Text('Supprimer'),
        ),
      if (!cancelled(r))
        TextButton(
          onPressed: () {
            Navigator.pop(context);
            form(r);
          },
          child: const Text('Modifier'),
        ),
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
    ]);
  }

  @override
  Widget build(BuildContext c) {
    final s = search.toLowerCase();
    return Scaffold(
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Rechercher (nom ou téléphone)', border: OutlineInputBorder(), isDense: true),
            onChanged: (v) => setState(() => search = v.trim()),
          ),
        ),
        Expanded(
          child: streamList(
            DB.i.col('clients').orderBy('name').snapshots(),
            search.isEmpty ? 'Aucun client. Ajoutez-en un avec le bouton « Client ».' : 'Aucun résultat.',
            (r) => ListTile(
              leading: Icon(Icons.person, color: cancelled(r) ? Colors.grey : null),
              title: Text('${r['name']}', style: cancelled(r) ? struck : null),
              subtitle: Text(cancelled(r) ? 'Supprimé' : '${r['phone'] ?? ''}'),
              onTap: () => details(r),
            ),
            where: (r) =>
                (S.admin || !cancelled(r)) && (s.isEmpty || '${r['name']}'.toLowerCase().contains(s) || '${r['phone']}'.contains(s)),
          ),
        ),
      ]),
      floatingActionButton: FloatingActionButton.extended(onPressed: form, icon: const Icon(Icons.add), label: const Text('Client')),
    );
  }
}

Future<void> showGarmentMeasures(BuildContext c, String clientName, Map? measures, String garment) async {
  final selected = measuresFor(measures, garment);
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

// ---------- Commandes ----------

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key});
  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  Period period = Period.thisMonth();
  bool showCancelled = false;

  Future<void> create() async {
    final clients = (await DB.i.list(DB.i.col('clients').orderBy('name'))).where((x) => !cancelled(x)).toList();
    final garments = (await DB.i.list(DB.i.col('garments').orderBy('name'))).where((x) => x['active'] != false).toList();
    final tailors = (await DB.i.list(DB.i.col('users').where('role', isEqualTo: 'tailor'))).where((x) => x['active'] == true).toList();
    if (!mounted) return;
    if (clients.isEmpty || tailors.isEmpty || garments.isEmpty) {
      return toast(context, 'Il faut au moins un client et un compte couturier (créé par l\'administrateur).');
    }
    String cl = clients.first['id'], g = garments.first['id'], t = tailors.first['id'];
    final qty = TextEditingController(text: '1');
    final due = TextEditingController(text: dayIso(DateTime.now().add(const Duration(days: 7))));
    final note = TextEditingController();
    DropdownMenuItem<String> item(Doc r) => DropdownMenuItem(value: r['id'] as String, child: Text('${r['name']}', overflow: TextOverflow.ellipsis));

    Future<bool> save({bool allowDuplicate = false}) async {
      try {
        await DB.i.createOrder(client: cl, garment: g, tailor: t, qty: int.tryParse(qty.text.trim()) ?? 0, due: due.text, note: note.text, allowDuplicate: allowDuplicate);
        return true;
      } on DuplicateOrder catch (e) {
        if (!mounted) return false;
        var again = false;
        await dialog(context, 'Commande en double ?', Text('${e.message}\n\nEnregistrer quand même une deuxième commande ?'), [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Non')),
          FilledButton(
              onPressed: () {
                again = true;
                Navigator.pop(context);
              },
              child: const Text('Oui, c\'est une nouvelle commande')),
        ]);
        return again ? save(allowDuplicate: true) : false;
      } catch (e) {
        if (mounted) toast(context, Auth.message(e));
        return false;
      }
    }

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
              DueField(controller: due),
              input(note, 'Instructions'),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(x), child: const Text('Annuler')),
            FilledButton(
              onPressed: () async {
                if (await save() && x.mounted) Navigator.pop(x);
              },
              child: const Text('Affecter'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> manage(Doc o) async {
    final due = DB.dueOf(o);
    await dialog(context, '${o['clientName']} • ${o['garmentName']}', Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (cancelled(o)) Text('Supprimée : ${o['cancelReason']}', style: const TextStyle(color: Colors.red)),
      Text('Couturier : ${o['tailorName']}'),
      Text('Quantité : ${o['qty']} • Tarif : ${money(n(o['cost']))}'),
      Text('Échéance : ${o['due']}'),
      Text('Production : ${statusLabel(o['pstatus'])} (déclaré ${o['declared']}, accepté ${o['accepted']})'),
      Text('Payé : ${money(n(o['paid']))}${due > 0 ? ' • Reste ${money(due)}' : ''}'),
      Text('Créée le ${shortDate(o['created'])}'),
      if ('${o['note'] ?? ''}'.isNotEmpty) Text('Instructions : ${o['note']}'),
    ]), [
      if (S.admin && !cancelled(o)) ...[
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          onPressed: () async {
            Navigator.pop(context);
            final reason = await askReason(context, 'Supprimer la commande', '${o['clientName']} • ${o['qty']} ${o['garmentName']} • ${o['tailorName']}'
                '${n(o['paid']) > 0 ? '\nLes paiements (${money(n(o['paid']))}) seront aussi annulés.' : ''}');
            if (reason != null && mounted) await guard(context, () => DB.i.cancelOrder(o['id'], reason));
          },
          child: const Text('Supprimer'),
        ),
        TextButton(
          onPressed: () {
            Navigator.pop(context);
            edit(o);
          },
          child: const Text('Modifier'),
        ),
      ],
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
    ]);
  }

  Future<void> edit(Doc o) async {
    final qty = TextEditingController(text: '${o['qty']}'), due = TextEditingController(text: '${o['due']}');
    final note = TextEditingController(text: '${o['note'] ?? ''}'), cost = TextEditingController(text: '${n(o['cost']).round()}');
    await dialog(context, 'Modifier la commande', Column(mainAxisSize: MainAxisSize.min, children: [
      Text('${o['clientName']} • ${o['garmentName']} • ${o['tailorName']}'),
      const SizedBox(height: 8),
      input(qty, 'Quantité', number: true),
      input(cost, 'Tarif unitaire FCFA', number: true),
      DueField(controller: due),
      input(note, 'Instructions'),
    ]), [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(
        onPressed: () async {
          final ok = await guard(context, () => DB.i.updateOrder(o['id'], qty: int.tryParse(qty.text.trim()) ?? 0, due: due.text, note: note.text, cost: parseAmount(cost.text) ?? 0));
          if (ok && mounted) Navigator.pop(context);
        },
        child: const Text('Enregistrer'),
      ),
    ]);
  }

  @override
  Widget build(BuildContext c) {
    final today = dayIso(DateTime.now());
    final stream = S.admin
        ? DB.inPeriod(DB.i.col('orders'), 'created', period).snapshots()
        : DB.i.col('orders').orderBy('created', descending: true).limit(300).snapshots();
    return Scaffold(
      body: Column(children: [
        if (S.admin) ...[
          PeriodBar(value: period, onChanged: (p) => setState(() => period = p)),
          SwitchListTile(dense: true, title: const Text('Afficher les commandes supprimées'), value: showCancelled, onChanged: (v) => setState(() => showCancelled = v)),
        ],
        Expanded(
          child: streamList(
            stream,
            'Aucune commande.',
            (r) {
              final late = r['status'] == 'EN_COURS' && '${r['due']}'.compareTo(today) < 0;
              final x = cancelled(r);
              return ListTile(
                leading: Icon(x ? Icons.delete_outline : (r['status'] == 'TERMINEE' ? Icons.check_circle : Icons.assignment),
                    color: x ? Colors.grey : (r['status'] == 'TERMINEE' ? Colors.green : (late ? Colors.red : null))),
                title: Text('${r['clientName']} • ${r['qty']} ${r['garmentName']}', style: x ? struck : null),
                subtitle: Text(x
                    ? 'Supprimée : ${r['cancelReason']}'
                    : '${r['tailorName']} • Échéance ${r['due']}${late ? ' (en retard)' : ''} • ${statusLabel(r['pstatus'])}'),
                trailing: S.admin ? Text(shortDate(r['created']).split(' ').first, style: const TextStyle(fontSize: 11)) : null,
                onTap: () => manage(r),
              );
            },
            where: (r) => showCancelled || !cancelled(r),
          ),
        ),
      ]),
      floatingActionButton: FloatingActionButton.extended(onPressed: create, icon: const Icon(Icons.add), label: const Text('Créer / affecter')),
    );
  }
}

/// Champ date limite avec calendrier.
class DueField extends StatelessWidget {
  const DueField({super.key, required this.controller});
  final TextEditingController controller;
  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: controller,
          readOnly: true,
          decoration: const InputDecoration(labelText: 'Date limite', border: OutlineInputBorder(), isDense: true, suffixIcon: Icon(Icons.calendar_month)),
          onTap: () async {
            final now = DateTime.now();
            final init = DateTime.tryParse(controller.text) ?? now;
            final d = await showDatePicker(context: c, initialDate: init, firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year + 2));
            if (d != null) controller.text = dayIso(d);
          },
        ),
      );
}

class ValidatePage extends StatelessWidget {
  const ValidatePage({super.key});

  Future<void> validate(BuildContext context, Doc r) async {
    final q = TextEditingController(text: '${r['declared']}');
    final reason = TextEditingController();
    Future<void> done(Future<void> Function() f) async {
      if (await guard(context, f) && context.mounted) Navigator.pop(context);
    }

    await dialog(context, 'Contrôle de production', Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${r['clientName']} • ${r['garmentName']}'),
      Text('Couturier : ${r['tailorName']}'),
      Text('Commandé : ${r['qty']} • Déclaré : ${r['declared']}'),
      const SizedBox(height: 8),
      input(q, 'Quantité acceptée', number: true),
      input(reason, 'Motif si à reprendre'),
    ]), [
      TextButton(onPressed: () => done(() => DB.i.reject(r['id'], reason.text)), child: const Text('À reprendre')),
      FilledButton(onPressed: () => done(() => DB.i.validate(r['id'], int.tryParse(q.text.trim()) ?? -1)), child: const Text('Valider')),
    ]);
  }

  @override
  Widget build(BuildContext c) => streamList(
        DB.i.col('orders').where('pstatus', isEqualTo: 'A_VALIDER').snapshots(),
        'Aucune production en attente de validation.',
        (r) => ListTile(
          title: Text('${r['clientName']} • ${r['garmentName']}'),
          subtitle: Text('${r['tailorName']} • quantité déclarée ${r['declared']} / ${r['qty']}'),
          trailing: FilledButton(onPressed: () => validate(c, r), child: const Text('Contrôler')),
        ),
        where: (r) => !cancelled(r),
        sort: (a, b) => '${a['declaredAt']}'.compareTo('${b['declaredAt']}'),
      );
}

class TariffsPage extends StatefulWidget {
  const TariffsPage({super.key});
  @override
  State<TariffsPage> createState() => _TariffsPageState();
}

class _TariffsPageState extends State<TariffsPage> {
  Future<List<Doc>> load() async {
    final tailors = (await DB.i.list(DB.i.col('users').where('role', isEqualTo: 'tailor'))).where((t) => t['active'] == true).toList();
    final garments = (await DB.i.list(DB.i.col('garments'))).where((g) => g['active'] != false).toList();
    final tariffs = {for (final t in await DB.i.list(DB.i.col('tariffs'))) t['id']: t['cost']};
    final rows = [
      for (final t in tailors)
        for (final g in garments) {'tailor': t['id'], 'tailorName': t['name'], 'garment': g['id'], 'garmentName': g['name'], 'cost': tariffs[DB.tariffId(t['id'], g['id'])]},
    ];
    rows.sort((a, b) => '${a['tailorName']}${a['garmentName']}'.compareTo('${b['tailorName']}${b['garmentName']}'));
    return rows;
  }

  Future<void> edit(Doc r) async {
    final v = TextEditingController(text: r['cost'] == null ? '' : '${n(r['cost']).round()}');
    await dialog(context, 'Tarif de couture', Column(mainAxisSize: MainAxisSize.min, children: [
      Text('${r['tailorName']} • ${r['garmentName']}'),
      const SizedBox(height: 8),
      input(v, 'Coût unitaire FCFA', number: true),
    ]), [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(
        onPressed: () async {
          final x = parseAmount(v.text);
          if (x == null) return toast(context, 'Montant invalide.');
          if (await guard(context, () => DB.i.setTariff(r['tailor'], r['garment'], x)) && mounted) {
            Navigator.pop(context);
            setState(() {});
          }
        },
        child: const Text('Enregistrer'),
      ),
    ]);
  }

  @override
  Widget build(BuildContext c) => FutureBuilder<List<Doc>>(
        future: load(),
        builder: (c, s) {
          if (s.hasError) return empty(Auth.message(s.error!));
          if (!s.hasData) return loading();
          if (s.data!.isEmpty) return empty('Aucun couturier actif. L\'administrateur crée les comptes couturiers dans « Équipe ».');
          return ListView(
            children: s.data!
                .map((r) => ListTile(
                      title: Text('${r['tailorName']} • ${r['garmentName']}'),
                      subtitle: Text(r['cost'] == null ? 'Tarif non défini' : money(n(r['cost'])), style: TextStyle(color: r['cost'] == null ? Colors.orange : null)),
                      trailing: IconButton(icon: const Icon(Icons.edit), onPressed: () => edit(r)),
                    ))
                .toList(),
          );
        },
      );
}

// ---------- Couturier ----------

Stream<QuerySnapshot<Doc>> myOrders() => DB.i.col('orders').where('tailor', isEqualTo: S.id).snapshots();

class TailorPage extends StatelessWidget {
  const TailorPage({super.key});

  Future<void> declare(BuildContext context, Doc r) async {
    final q = TextEditingController(text: '${r['qty']}');
    await dialog(context, 'Déclarer la production', Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${r['clientName']} • ${r['garmentName']}'),
      Text('Quantité commandée : ${r['qty']}'),
      if ('${r['prodNote'] ?? ''}'.isNotEmpty && r['pstatus'] == 'A_REPRENDRE') Text('Motif du rejet : ${r['prodNote']}', style: const TextStyle(color: Colors.red)),
      const SizedBox(height: 8),
      input(q, 'Quantité cousue', number: true),
    ]), [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(
        onPressed: () async {
          if (await guard(context, () => DB.i.declare(r['id'], int.tryParse(q.text.trim()) ?? -1)) && context.mounted) Navigator.pop(context);
        },
        child: const Text('Soumettre'),
      ),
    ]);
  }

  @override
  Widget build(BuildContext c) => streamList(
        myOrders(),
        'Aucun travail affecté pour le moment.',
        (r) => Card(
          child: ListTile(
            title: Text('${r['clientName']} • ${r['garmentName']}'),
            subtitle: Text([
              'Échéance ${r['due']} • Demandé ${r['qty']} • Déclaré ${r['declared']}',
              statusLabel(r['pstatus']),
              if ('${r['note'] ?? ''}'.isNotEmpty) 'Instructions : ${r['note']}',
            ].join('\n')),
            isThreeLine: true,
            onTap: () => showGarmentMeasures(c, '${r['clientName']}', r['measures'] as Map?, '${r['garmentName']}'),
            trailing: r['pstatus'] == 'VALIDE'
                ? const Icon(Icons.check_circle, color: Colors.green)
                : IconButton(tooltip: 'Déclarer', icon: const Icon(Icons.task_alt), onPressed: () => declare(c, r)),
          ),
        ),
        where: (r) => !cancelled(r),
        sort: (a, b) {
          final v = (a['pstatus'] == 'VALIDE' ? 1 : 0) - (b['pstatus'] == 'VALIDE' ? 1 : 0);
          return v != 0 ? v : '${a['due']}'.compareTo('${b['due']}');
        },
      );
}

class MyPaymentsPage extends StatelessWidget {
  const MyPaymentsPage({super.key});
  @override
  Widget build(BuildContext c) => streamList(
        myOrders(),
        'Aucun travail validé pour le moment.',
        (r) {
          final total = n(r['accepted']) * n(r['cost']), paid = n(r['paid']);
          return ListTile(
            leading: Icon(paid >= total ? Icons.check_circle : Icons.hourglass_bottom, color: paid >= total ? Colors.green : Colors.orange),
            title: Text('${r['clientName']} • ${r['garmentName']}'),
            subtitle: Text('Accepté ${r['accepted']} × ${money(n(r['cost']))} = ${money(total)}\nPayé ${money(paid)} • Reste ${money(total - paid)}'),
            isThreeLine: true,
          );
        },
        where: (r) => !cancelled(r) && r['pstatus'] == 'VALIDE',
        sort: (a, b) => '${b['validatedAt']}'.compareTo('${a['validatedAt']}'),
      );
}

// ---------- Caisse ----------

class CashierPage extends StatelessWidget {
  const CashierPage({super.key});

  Future<void> pay(BuildContext context, Doc r) async {
    final d = DB.dueOf(r);
    final a = TextEditingController(text: d.toStringAsFixed(0)), ref = TextEditingController();
    String method = 'CASH';
    await showDialog(
      context: context,
      builder: (x) => StatefulBuilder(
        builder: (x, sd) => AlertDialog(
          title: const Text('Paiement couturier'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r['tailorName']} • ${r['garmentName']}'),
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
                final amount = parseAmount(a.text) ?? 0;
                if (await guard(context, () => DB.i.pay(r['id'], amount, method, ref.text))) {
                  if (x.mounted) Navigator.pop(x);
                  if (context.mounted) toast(context, 'Paiement de ${money(amount)} enregistré.');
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
  Widget build(BuildContext c) => streamList(
        DB.i.col('orders').where('pstatus', isEqualTo: 'VALIDE').snapshots(),
        'Aucun couturier à payer. Les travaux apparaissent ici après validation par le gestionnaire.',
        (r) => ListTile(
          title: Text('${r['tailorName']} • ${r['garmentName']}'),
          subtitle: Text('${r['clientName']} • Accepté ${r['accepted']} • Tarif ${money(n(r['cost']))}\nDéjà payé ${money(n(r['paid']))} • Reste ${money(DB.dueOf(r))}'),
          isThreeLine: true,
          trailing: IconButton(tooltip: 'Payer', onPressed: () => pay(c, r), icon: const Icon(Icons.payments)),
        ),
        where: (r) => DB.dueOf(r) > 0.001,
        sort: (a, b) => '${a['validatedAt']}'.compareTo('${b['validatedAt']}'),
      );
}

class FinancePage extends StatefulWidget {
  const FinancePage({super.key});
  @override
  State<FinancePage> createState() => _FinancePageState();
}

class _FinancePageState extends State<FinancePage> {
  late Period period = S.admin ? Period.thisMonth() : Period.today();
  bool showCancelled = false;

  Future<void> entry(String kind, [Doc? old]) async {
    final a = TextEditingController(text: old == null ? '' : '${n(old['amount']).round()}'), d = TextEditingController(text: old?['description'] ?? '');
    final cats = [...(kind == 'IN' ? incomeCategories : expenseCategories)];
    if (old != null && !cats.contains(old['category'])) cats.add(old['category']);
    String cat = old?['category'] ?? cats.first, method = old?['method'] ?? 'CASH';
    await showDialog(
      context: context,
      builder: (x) => StatefulBuilder(
        builder: (x, sd) => AlertDialog(
          title: Text(old != null ? 'Modifier le mouvement' : (kind == 'IN' ? 'Nouvelle recette' : 'Nouvelle dépense')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              input(a, 'Montant FCFA', number: true),
              input(d, 'Motif'),
              DropdownButtonFormField<String>(initialValue: cat, decoration: const InputDecoration(labelText: 'Catégorie'), items: cats.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(), onChanged: (v) => sd(() => cat = v!)),
              if (old == null)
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
                final amount = parseAmount(a.text) ?? 0;
                final ok = await guard(
                    context,
                    () => old == null
                        ? DB.i.addCash(kind: kind, category: cat, amount: amount, description: d.text, method: method)
                        : DB.i.updateCash(old['id'], amount: amount, category: cat, description: d.text));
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

  Future<void> manage(Doc r) async {
    if (!S.admin || cancelled(r)) return;
    final isPayment = r['payment'] != null;
    await dialog(context, '${r['category']} • ${money(n(r['amount']))}', Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text('${r['description'] ?? ''}'),
      Text('Le ${shortDate(r['created'])}'),
      if (isPayment) const Text('\nPaiement couturier : la suppression rendra le montant de nouveau dû au couturier.', style: TextStyle(color: Colors.grey)),
    ]), [
      TextButton(
        style: TextButton.styleFrom(foregroundColor: Colors.red),
        onPressed: () async {
          Navigator.pop(context);
          final reason = await askReason(context, 'Supprimer le mouvement', '${r['category']} • ${money(n(r['amount']))}\n${r['description'] ?? ''}');
          if (reason != null && mounted && await guard(context, () => DB.i.cancelCash(r['id'], reason)) && mounted) setState(() {});
        },
        child: const Text('Supprimer'),
      ),
      if (!isPayment)
        TextButton(
          onPressed: () {
            Navigator.pop(context);
            entry('${r['kind']}', r);
          },
          child: const Text('Modifier'),
        ),
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
    ]);
  }

  @override
  Widget build(BuildContext c) {
    final canWrite = S.role == 'cashier' || S.admin;
    return Scaffold(
      body: Column(children: [
        PeriodBar(value: period, onChanged: (p) => setState(() => period = p)),
        if (S.admin) SwitchListTile(dense: true, title: const Text('Afficher les mouvements supprimés'), value: showCancelled, onChanged: (v) => setState(() => showCancelled = v)),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Doc>>(
            stream: DB.inPeriod(DB.i.col('cash'), 'created', period).snapshots(),
            builder: (c, s) {
              if (s.hasError) return empty(Auth.message(s.error!));
              if (!s.hasData) return loading();
              final all = DB.docs(s.data!);
              final valid = all.where((r) => !cancelled(r));
              final inc = valid.where((r) => r['kind'] == 'IN').fold<num>(0, (t, r) => t + n(r['amount']));
              final out = valid.where((r) => r['kind'] != 'IN').fold<num>(0, (t, r) => t + n(r['amount']));
              final rows = all.where((r) => showCancelled || !cancelled(r)).toList();
              return ListView(padding: const EdgeInsets.only(bottom: 140), children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(children: [
                    Expanded(child: metric('Recettes', money(inc))),
                    Expanded(child: metric('Dépenses', money(out))),
                    Expanded(child: metric('Solde', money(inc - out))),
                  ]),
                ),
                if (rows.isEmpty) empty('Aucun mouvement sur cette période.'),
                ...rows.map((r) {
                  final x = cancelled(r), inc = r['kind'] == 'IN';
                  return ListTile(
                    leading: Icon(inc ? Icons.arrow_downward : Icons.arrow_upward, color: x ? Colors.grey : (inc ? Colors.green : Colors.red)),
                    title: Text('${r['category']} • ${inc ? '+' : '−'}${money(n(r['amount']))}', style: x ? struck : null),
                    subtitle: Text(x
                        ? 'Supprimé : ${r['cancelReason']}'
                        : '${r['description'] ?? ''} • ${r['method'] == 'MOBILE_MONEY' ? 'Mobile Money' : 'Espèces'} • ${shortDate(r['created'])}'),
                    onTap: () => manage(r),
                  );
                }),
              ]);
            },
          ),
        ),
      ]),
      floatingActionButton: !canWrite
          ? null
          : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              FloatingActionButton.extended(heroTag: 'in', onPressed: () => entry('IN'), icon: const Icon(Icons.add), label: const Text('Recette')),
              const SizedBox(height: 12),
              FloatingActionButton.extended(heroTag: 'out', onPressed: () => entry('OUT'), icon: const Icon(Icons.remove), label: const Text('Dépense')),
            ]),
    );
  }
}

// ---------- Équipe (administrateur) ----------

class UsersPage extends StatelessWidget {
  const UsersPage({super.key});

  Future<void> add(BuildContext context) async {
    final n = TextEditingController(), login = TextEditingController(), pin = TextEditingController();
    String role = 'tailor';
    var busy = false;
    await showDialog(
      context: context,
      builder: (x) => StatefulBuilder(
        builder: (x, sd) => AlertDialog(
          title: const Text('Créer un utilisateur'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              input(n, 'Nom'),
              input(login, 'Identifiant de connexion (ex. : awa.diop)'),
              input(pin, 'PIN (4 à 6 chiffres)', number: true, obscure: true),
              DropdownButtonFormField<String>(
                initialValue: role,
                decoration: const InputDecoration(labelText: 'Rôle'),
                items: [for (final e in roleLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => sd(() => role = v!),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(x), child: const Text('Annuler')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      sd(() => busy = true);
                      final ok = await guard(context, () => Auth.createAccount(login.text.trim().toLowerCase(), n.text, role, pin.text));
                      if (x.mounted) sd(() => busy = false);
                      if (ok && x.mounted) Navigator.pop(x);
                      if (ok && context.mounted) toast(context, 'Compte créé : identifiant « ${login.text.trim().toLowerCase()} ».');
                    },
              child: Text(busy ? 'Création…' : 'Créer'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> manage(BuildContext context, Doc r) async {
    final active = r['active'] == true;
    await dialog(context, '${r['name']}', Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text('Identifiant : ${r['login']}'),
      Text('Rôle : ${roleLabel(r['role'])}'),
      Text('État : ${active ? 'actif' : 'désactivé'}'),
      const SizedBox(height: 8),
      const Text('PIN oublié : désactivez ce compte et créez-en un nouveau. Chacun peut changer son PIN depuis le menu « Compte ».',
          style: TextStyle(color: Colors.grey)),
    ]), [
      if (r['id'] != S.id)
        TextButton(
          onPressed: () async {
            if (await guard(context, () => DB.i.setUserActive(r['id'], !active)) && context.mounted) Navigator.pop(context);
          },
          child: Text(active ? 'Désactiver' : 'Réactiver'),
        ),
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
    ]);
  }

  @override
  Widget build(BuildContext c) => Scaffold(
        body: streamList(
          DB.i.col('users').snapshots(),
          'Aucun utilisateur.',
          (r) {
            final active = r['active'] == true;
            return ListTile(
              leading: Icon(Icons.person, color: active ? null : Colors.grey),
              title: Text('${r['name']}', style: TextStyle(color: active ? null : Colors.grey)),
              subtitle: Text('${roleLabel(r['role'])} • ${r['login']}${active ? '' : ' • désactivé'}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => manage(c, r),
            );
          },
          sort: (a, b) {
            final x = (a['active'] == true ? 0 : 1) - (b['active'] == true ? 0 : 1);
            return x != 0 ? x : '${a['role']}${a['name']}'.compareTo('${b['role']}${b['name']}');
          },
        ),
        floatingActionButton: FloatingActionButton(onPressed: () => add(c), child: const Icon(Icons.add)),
      );
}
