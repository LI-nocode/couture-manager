# Aide-mémoire — Couture Manager

Ce document retrace tout ce qui a été fait jusqu'à la version 2 et explique comment refaire chaque étape.

---

## 1. Où se trouve quoi

| Élément | Emplacement |
|---|---|
| Code de l'application (Flutter) | `lib/` : `main.dart` (écrans), `data.dart` (données et calculs), `auth.dart` (connexion), `firebase_options.dart` (paramètres Firebase) |
| Tests automatiques | `test/` (application) et `rules-test/` (règles de sécurité) |
| Règles de sécurité Firebase | `firestore.rules` → à copier dans la console Firebase |
| Compilation automatique | `.github/workflows/build.yml` (GitHub Actions) |
| Version web (iPhone, ordinateur) | https://couture-manager-b0642.web.app |
| Fichiers à installer | `release/` : `CoutureManager-v2-Android.apk`, `CoutureManager-v2-PlayStore.aab`, `CoutureManager-v2-iPhone-non-signe.ipa` |
| Dépôt GitHub (privé) | https://github.com/LI-nocode/couture-manager (compte **LI-nocode**) |
| Projet Firebase | **couture-manager-b0642** : https://console.firebase.google.com/project/couture-manager-b0642 |

> Ne jamais installer ce qui est dans `release/ancienne-v1-ne-pas-installer/` (ancienne version avec « Investisseur », sans partage en ligne).

---

## 2. Historique des étapes

### Étape 1 — Version 1 (application hors ligne)
- Point de départ : le fichier `main.dart` de l'application, avec une base de données **sur le téléphone uniquement**.
- Correction d'un bug : le menu de connexion débordait de l'écran.
- **Problème** : l'antivirus **Kaspersky bloque le téléchargement de Flutter** sur ce PC (adresse storage.googleapis.com jugée « dangereuse »).
- **Solution retenue** : compiler sur les serveurs de **GitHub** (GitHub Actions). Il a fallu :
  1. installer **Git** sur le PC ;
  2. se connecter à GitHub (compte LI-nocode) ;
  3. créer le dépôt privé `couture-manager` ;
  4. envoyer le code → GitHub teste et compile automatiquement Android et iOS.

### Étape 2 — Version 2 (vos corrections)
Demandes réalisées :
1. **« Investisseur » remplacé par « Administrateur »** partout.
2. **Connexion internet / partage des données** : passage à **Firebase** (service de Google). Chaque acteur se connecte sur son téléphone et voit les mêmes données en direct. Fonctionne aussi sans réseau : les opérations partent au retour de la connexion.
3. **Filtres par date** (Aujourd'hui, 7 jours, Ce mois, Tout, ou « Période… » avec un calendrier) dans Commandes, Finances, Journal.
4. **Bilan entre deux dates** (onglet Bilan), avec le bouton « Copier le bilan » pour WhatsApp ou SMS.
5. **Corriger les erreurs** : l'administrateur peut **modifier** ou **supprimer** une commande, un paiement, un mouvement de caisse ou un client en double. Un motif est obligatoire. L'élément sort des totaux mais reste visible dans le **Journal**.
6. **Prévention des doublons** : l'application demande « Commande en double ? » si une commande identique a été saisie dans les 24 h.

Problèmes de compilation rencontrés et réglés : analyse « lint » Android qui plantait sur Firebase, passage d'iOS au système Swift Package Manager (iOS 15 minimum), erreur passagère « 429 Too Many Requests » (il suffit de relancer).

### Étape 3 — Mise en place de Firebase (faite par vous)
1. Création du projet Firebase **couture-manager-b0642**.
2. **Firestore Database** créée en mode production.
3. Ajout des applications :
   - Android : nom de package `com.couture.couture_manager` → fichier `google-services.json` ;
   - iOS : ID de bundle `com.couture.coutureManager` → fichier `GoogleService-Info.plist`.
4. Les deux fichiers ont été déposés dans le dossier du projet. Leurs paramètres ont été recopiés dans `lib/firebase_options.dart`.

### Étape 4 — Problèmes au premier lancement et solutions
| Message | Cause | Solution |
|---|---|---|
| Ancien écran avec « Investisseur » | L'**ancien APK** (v1) avait été installé | Installer `CoutureManager-v2-Android.apk` |
| « Erreur de connexion (unknown) » | **Authentication non activé** dans Firebase | Console Firebase → Authentication → **Commencer** → **E-mail/Mot de passe** → Activer → Enregistrer |
| Simulateur : « Function not found: exists » | Écriture des chemins dans les règles | `firestore.rules` corrigé (chemins `/databases/(default)/documents/...`) |
| « Accès refusé par le serveur » à la création d'équipe | **Ancienne version des règles** publiée | Recopier `firestore.rules` en entier → Firestore → Règles → **Publier** |

### Étape 5 — Mise en service
1. Premier lancement : création du **compte administrateur** (nom, identifiant, PIN, confirmation).
2. Onglet **Équipe** : création des comptes du gérant, de la caisse et des couturiers.
3. Installation de l'APK v2 sur les téléphones de l'équipe.

---

## 3. Utilisation au quotidien

**Connexion** : identifiant (minuscules, sans espace) + PIN de 4 à 6 chiffres.

**Rôles et onglets**
| Rôle | Onglets |
|---|---|
| Administrateur | Bilan, Commandes, Clients, Finances, Journal, Équipe |
| Gérant | Tableau de bord, Clients, Commandes, Validation, Tarifs |
| Caisse | Paiements des couturiers, Finances |
| Couturier | Mes commandes, Mes paiements |

**PIN oublié** : l'administrateur ne peut pas changer le PIN d'un autre. Il **désactive** le compte dans Équipe et en **crée un nouveau**. Chacun peut changer son propre PIN depuis le menu « Compte » en haut à droite.

---

## 4. Refaire une nouvelle version de l'application

1. Demander la modification à Claude dans ce dossier de projet.
2. Claude modifie le code et l'envoie sur GitHub. GitHub lance alors automatiquement :
   - les tests de l'application ;
   - le test des règles de sécurité (émulateur Firebase) ;
   - la compilation **Android** (APK + AAB) et **iOS** (IPA non signée).
   Durée : environ 10 minutes.
3. Suivre l'avancement sur https://github.com/LI-nocode/couture-manager/actions (pastille verte = réussi).
4. Récupérer les fichiers : ouvrir la dernière exécution → section **Artifacts** → `android` et `ios-unsigned`. Claude peut aussi les télécharger dans `release/`.
5. **Si `firestore.rules` a changé** : le recopier en entier dans la console Firebase → Firestore → Règles → **Publier**.
6. Désinstaller l'ancienne version sur les téléphones si besoin, puis installer le nouvel APK.

> Changer le numéro de version dans `pubspec.yaml` (ligne `version: 2.0.0+4` → par ex. `2.1.0+5`) pour que les téléphones Android acceptent la mise à jour par-dessus l'ancienne.

---

## 5. iPhone → version web

Le fichier `.ipa` est **non signé** et ne s'installe pas sur iPhone (il faudrait un compte Apple Developer à 99 $/an et TestFlight).
**Solution retenue : la version web**, gratuite, qui partage les mêmes données :

**Adresse : https://couture-manager-b0642.web.app**

Sur iPhone :
1. Ouvrir l'adresse dans **Safari** (pas Chrome).
2. Toucher le bouton **Partager** (carré avec une flèche vers le haut).
3. Choisir **« Sur l'écran d'accueil »**, puis **Ajouter**.
4. L'icône « Couture » apparaît comme une application ; se connecter avec son identifiant et son PIN.

Elle fonctionne aussi sur ordinateur (Chrome, Edge, Firefox) et sur Android.

**Mettre à jour la version web** (après une modification) :
1. Pousser le code sur GitHub : la compilation dépose le site sur la branche `web-build`.
2. Sur ce PC, Claude récupère cette branche dans `build/web` puis met en ligne avec l'outil Firebase installé dans `..\fbtools` (`firebase deploy --only hosting`).
3. Si l'outil n'est plus connecté : double-cliquer sur `connexion-firebase.bat` (dossier « python application couture »), répondre **n** aux questions et se connecter avec le compte Google du projet Firebase.

## 6. Play Store

Le fichier `.aab` sert à publier sur le Google Play Store (compte développeur Google : 25 $ une fois). Pour une publication officielle, il faudra ajouter une **clé de signature** propre à l'application (actuellement signée avec une clé de test).

---

## 7. Points de vigilance

- Firebase est **gratuit** à ce volume (offre Spark). Au-delà d'environ 50 000 lectures par jour, il faudra passer à l'offre payante.
- Ne rien supprimer à la main dans la console Firebase : passer par l'application, pour garder la trace dans le Journal.
- `google-services.json` et `GoogleService-Info.plist` sont gardés sur le PC mais volontairement **non envoyés** sur GitHub.
- Sur ce PC, Flutter ne s'installe pas à cause de Kaspersky : toutes les compilations passent par GitHub.
