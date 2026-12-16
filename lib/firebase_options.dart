import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Paramètres du projet Firebase (console Firebase > Paramètres du projet > Vos applications).
/// Ce ne sont pas des secrets : la sécurité repose sur les règles Firestore (firestore.rules).
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform =>
      kIsWeb ? web : (defaultTargetPlatform == TargetPlatform.iOS ? ios : android);

  // Version web (navigateur, iPhone via Safari) : application « Couture Manager Web » du projet Firebase.
  static const web = FirebaseOptions(
    apiKey: 'AIzaSyBcZWtDx27K-ORy9yeS-GyWpDBtzU1YdZ8',
    appId: '1:271308247471:web:fe3f4670dfdc3874121f5a',
    messagingSenderId: '271308247471',
    projectId: 'couture-manager-b0642',
    authDomain: 'couture-manager-b0642.firebaseapp.com',
    storageBucket: 'couture-manager-b0642.firebasestorage.app',
  );

  static bool get configured => !android.apiKey.startsWith('A_REMPLIR');

  static const android = FirebaseOptions(
    apiKey: 'AIzaSyBlaJsNhY90bF6GombJR6TlWw83boqCdBg',
    appId: '1:271308247471:android:876210b349aba5c1121f5a',
    messagingSenderId: '271308247471',
    projectId: 'couture-manager-b0642',
    storageBucket: 'couture-manager-b0642.firebasestorage.app',
  );

  static const ios = FirebaseOptions(
    apiKey: 'AIzaSyC8tnkiP-LQ8LAWir6FCdhpe_nTRTIplqs',
    appId: '1:271308247471:ios:6dd488669a0f0ca9121f5a',
    messagingSenderId: '271308247471',
    projectId: 'couture-manager-b0642',
    storageBucket: 'couture-manager-b0642.firebasestorage.app',
    iosBundleId: 'com.couture.coutureManager',
  );
}
