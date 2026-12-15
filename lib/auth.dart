import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'data.dart';

/// Connexion par identifiant + PIN, adossée à Firebase Authentication.
/// Chaque identifiant devient un e-mail technique (jamais affiché) et le PIN un mot de passe.
class Auth {
  static const _domain = 'couture-manager.app';
  static String emailOf(String login) => '${login.trim().toLowerCase()}@$_domain';
  // Firebase exige 6 caractères minimum : le PIN est complété par un préfixe fixe.
  static String passwordOf(String pin) => 'cm-pin-$pin';

  static FirebaseAuth get _fa => FirebaseAuth.instance;

  static String message(Object e) {
    if (e is BusinessError) return e.message;
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'invalid-credential':
        case 'wrong-password':
        case 'user-not-found':
        case 'invalid-email':
          return 'Identifiant ou PIN incorrect.';
        case 'network-request-failed':
          return 'Pas de connexion internet.';
        case 'too-many-requests':
          return 'Trop d\'essais. Réessayez dans quelques minutes.';
        case 'email-already-in-use':
          return 'Cet identifiant est déjà utilisé.';
        case 'requires-recent-login':
          return 'Reconnectez-vous puis recommencez.';
        case 'operation-not-allowed':
          return 'Activez « E-mail/Mot de passe » dans Firebase Authentication.';
      }
      if ('${e.message}'.contains('CONFIGURATION_NOT_FOUND')) {
        return 'Firebase Authentication n\'est pas activé : console Firebase > Authentication > Commencer, puis activez « E-mail/Mot de passe ».';
      }
      return 'Erreur de connexion (${e.code}).';
    }
    if (e is FirebaseException) {
      if (e.code == 'permission-denied') return 'Accès refusé par le serveur (droits insuffisants ou compte désactivé).';
      if (e.code == 'unavailable') return 'Serveur injoignable : vérifiez la connexion internet.';
      return 'Erreur serveur (${e.code}).';
    }
    return 'Erreur : $e';
  }

  /// Charge le profil de l'utilisateur déjà connecté (session conservée entre deux lancements).
  static Future<bool> restore() async {
    final u = _fa.currentUser;
    if (u == null) return false;
    try {
      return await _load(u.uid);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _load(String uid) async {
    final p = await DB.i.get('users', uid);
    if (p == null || p['active'] != true) {
      await signOut();
      return false;
    }
    S.id = uid;
    S.name = '${p['name']}';
    S.role = '${p['role']}';
    S.login = '${p['login']}';
    return true;
  }

  static Future<void> signIn(String login, String pin) async {
    final c = await _fa.signInWithEmailAndPassword(email: emailOf(login), password: passwordOf(pin));
    if (!await _load(c.user!.uid)) throw BusinessError('Ce compte est désactivé ou n\'existe plus.');
  }

  static Future<void> signOut() async {
    S.clear();
    await _fa.signOut();
  }

  /// Premier lancement : création du compte administrateur.
  static Future<void> setup(String name, String login, String pin) async {
    if (name.trim().isEmpty) throw BusinessError('Le nom est obligatoire.');
    if (!DB.loginPattern.hasMatch(login)) throw BusinessError('Identifiant : 3 à 20 caractères parmi a-z, 0-9, point, tiret.');
    if (!DB.pinPattern.hasMatch(pin)) throw BusinessError('Le PIN doit contenir 4 à 6 chiffres.');
    if (await DB.i.isSetupDone()) throw BusinessError('L\'application est déjà installée : connectez-vous.');
    final c = await _fa.createUserWithEmailAndPassword(email: emailOf(login), password: passwordOf(pin));
    await DB.i.setupFirstAdmin(c.user!.uid, login, name.trim());
  }

  /// Création d'un compte par l'administrateur, sans le déconnecter
  /// (instance Firebase secondaire).
  static Future<void> createAccount(String login, String name, String role, String pin) async {
    await DB.i.checkNewUser(login, name, role, pin);
    FirebaseApp app;
    try {
      app = Firebase.app('creation-compte');
    } catch (_) {
      app = await Firebase.initializeApp(name: 'creation-compte', options: Firebase.app().options);
    }
    final second = FirebaseAuth.instanceFor(app: app);
    final c = await second.createUserWithEmailAndPassword(email: emailOf(login), password: passwordOf(pin));
    await second.signOut();
    await DB.i.createUserDoc(c.user!.uid, login, name, role);
  }

  static Future<void> changeMyPin(String oldPin, String newPin) async {
    if (!DB.pinPattern.hasMatch(newPin)) throw BusinessError('Le PIN doit contenir 4 à 6 chiffres.');
    final u = _fa.currentUser;
    if (u == null) throw BusinessError('Vous n\'êtes pas connecté.');
    await u.reauthenticateWithCredential(EmailAuthProvider.credential(email: emailOf(S.login), password: passwordOf(oldPin)));
    await u.updatePassword(passwordOf(newPin));
  }
}
