# COUTURE MANAGER – version 2.0 (Android et iOS, données partagées en ligne)

Application Flutter de gestion d'atelier de couture. Les données sont partagées en ligne entre
les téléphones de tous les acteurs grâce à **Firebase** (Google). Sans réseau, l'application
continue de fonctionner et envoie les opérations dès que la connexion revient.

## Rôles
- **Administrateur** : bilan entre deux dates (copiable pour WhatsApp), commandes, clients et finances
  filtrables par date, journal, équipe. Il peut **modifier** une commande ou un mouvement de caisse
  et **supprimer** une erreur (commande en double, paiement en trop, client en double) : l'opération
  sort des totaux mais reste visible dans le journal avec son motif.
- **Gestionnaire** : clients et mensurations, commandes/affectations, validation, tarifs.
- **Caissière** : paiement des couturiers, recettes et dépenses.
- **Couturier** : travaux affectés, mesures utiles au vêtement, déclaration, suivi de ses paiements.

Une commande identique (même client, vêtement, couturier et quantité dans les 24 h) déclenche un
avertissement « Commande en double ? » avant d'être enregistrée.

## Mise en service de Firebase (une seule fois)
1. https://console.firebase.google.com → **Créer un projet** (ex. `couture-manager`, Analytics inutile).
2. **Authentication** → Commencer → **E-mail/Mot de passe** → Activer.
3. **Firestore Database** → Créer une base de données → mode **production** → région proche
   (ex. `africa-south1` ou `europe-west1`).
4. Firestore → onglet **Règles** → remplacer tout par le contenu de [`firestore.rules`](firestore.rules) → **Publier**.
5. Paramètres du projet (roue dentée) → **Vos applications** :
   - Android, nom du package `com.couture.couture_manager` → télécharger `google-services.json` ;
   - iOS, ID du bundle `com.couture.coutureManager` → télécharger `GoogleService-Info.plist`.
6. Reporter les valeurs de ces deux fichiers dans [`lib/firebase_options.dart`](lib/firebase_options.dart), puis recompiler.

Au premier lancement, l'application propose de **créer le compte administrateur** ; l'administrateur
crée ensuite les comptes de l'équipe (identifiant + PIN) dans « Équipe ».

Gratuit (offre Spark) pour un atelier : 50 000 lectures et 20 000 écritures par jour.

## Structure
- `lib/data.dart` : données Firestore et toutes les règles métier (contrôles, annulations, bilan, journal).
- `lib/auth.dart` : connexion identifiant + PIN (Firebase Authentication).
- `lib/main.dart` : interfaces par rôle.
- `firestore.rules` : droits de chaque rôle, vérifiés par le serveur.
- `test/` : 22 tests automatiques (base Firestore simulée).

## Compilation
Chaque envoi sur GitHub lance `.github/workflows/build.yml` : analyse, tests, APK + AAB Android,
IPA iOS **non signée** (à signer avec un compte Apple Developer pour l'installer sur iPhone).

## Limites
- PIN oublié : l'administrateur désactive le compte et en crée un nouveau (changer le PIN d'un autre
  utilisateur demanderait Cloud Functions, offre payante).
- La toute première connexion d'un téléphone nécessite internet.
