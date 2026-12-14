import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Paramètres du projet Firebase (console Firebase > Paramètres du projet > Vos applications).
/// Ce ne sont pas des secrets : la sécurité repose sur les règles Firestore (firestore.rules).
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform => defaultTargetPlatform == TargetPlatform.iOS ? ios : android;

  static bool get configured => !android.apiKey.startsWith('A_REMPLIR');

  static const android = FirebaseOptions(
    apiKey: 'A_REMPLIR',
    appId: 'A_REMPLIR',
    messagingSenderId: 'A_REMPLIR',
    projectId: 'A_REMPLIR',
  );

  static const ios = FirebaseOptions(
    apiKey: 'A_REMPLIR',
    appId: 'A_REMPLIR',
    messagingSenderId: 'A_REMPLIR',
    projectId: 'A_REMPLIR',
    iosBundleId: 'com.couture.coutureManager',
  );
}
