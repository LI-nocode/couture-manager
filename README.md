# COUTURE MANAGER – version 1.2 (Android et iOS)

Application Flutter hors ligne (SQLite) de gestion d'atelier de couture.

## Comptes de démonstration (PIN 1234 — à changer avant usage réel)
- Investisseur : `admin` — pilotage, finances (consultation), journal, équipe (création, PIN, désactivation)
- Gestionnaire : `manager` — clients et mensurations, commandes/affectations, validation, tarifs
- Caissière : `cashier` — paiement des couturiers, recettes et dépenses
- Couturier : `tailor1` — travaux affectés, mesures du vêtement, déclaration, suivi de ses paiements

Circuit : déclaration du couturier → validation du gestionnaire → paiement par la caissière.
Le montant dû = quantité acceptée × tarif figé au moment de l'affectation − paiements déjà faits.

## Structure
- `lib/data.dart` : base SQLite et toutes les règles métier (contrôles, transactions, journal d'audit).
- `lib/main.dart` : interfaces par rôle.
- `test/` : tests automatiques (règles métier et écrans).

## Commandes
```
flutter pub get
flutter analyze
flutter test
flutter build apk --release          # Android : build/app/outputs/flutter-apk/app-release.apk
flutter build appbundle --release    # Play Store : build/app/outputs/bundle/release/app-release.aab
flutter build ios --release          # iOS : uniquement sur un Mac avec Xcode
```

## iOS
iOS ne se compile que sur macOS (Xcode). Deux options :
1. **GitHub Actions** (fourni : `.github/workflows/build.yml`) : poussez le projet sur GitHub ;
   la compilation produit un APK, un AAB et une IPA **non signée**.
2. **Un Mac** : `flutter build ipa` après avoir choisi votre équipe Apple dans Xcode
   (`ios/Runner.xcworkspace` > Signing & Capabilities).

Pour installer sur iPhone ou publier (TestFlight / App Store), il faut un compte Apple Developer (99 USD/an)
et signer l'application.

## Android – signature
L'APK de release est signé avec la clé de débogage : il s'installe directement sur un téléphone,
mais pour le Play Store il faut créer votre propre keystore (voir docs Flutter « Build and release an Android app »).

## Limites
- Données sur un seul appareil ; pas encore de synchronisation entre téléphones (`sync_queue` est prête).
- Pas de sauvegarde distante, d'export PDF/Excel ni de notifications.
