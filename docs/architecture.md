# COUTURE MANAGER 1.1 – architecture

Flutter Android + SQLite local. Chaque rôle reçoit une navigation distincte.

- Administrateur (`admin`) : indicateurs agrégés, journal d'audit, équipe.
- Gestionnaire : clients/mesures, commandes/affectations, validation, tarifs.
- Caissière : paiements des couturiers après validation, dépenses et caisse.
- Couturier : travaux affectés, mesures filtrées par type de vêtement, déclaration de production.

La fiche client conserve les mensurations principales et complémentaires en JSON. À la création d'une ligne de commande, `items.measures_snapshot` fige les mesures du client. Les mesures anciennes ne sont donc pas modifiées si la fiche client évolue ensuite.

Cycle : A_FAIRE → A_VALIDER → VALIDE → paiement partiel/total. Rejet : A_REPRENDRE. Le montant dû au couturier repose sur quantité acceptée × tarif enregistré au moment de l'affectation, moins paiements déjà enregistrés.

La base SQLite permet l'usage hors ligne sur un seul appareil. Pour plusieurs téléphones, prévoir une API sécurisée (FastAPI) et PostgreSQL, avec synchronisation idempotente de la file `sync_queue`, gestion des conflits et authentification sécurisée.
