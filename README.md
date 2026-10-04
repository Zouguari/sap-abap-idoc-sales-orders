# Interface IDoc entrante de commandes clients — ABAP classique

Interface entrante qui reçoit des commandes clients d'un système externe sous forme d'IDoc personnalisé, crée les commandes dans SAP S/4HANA, journalise chaque traitement et permet de retraiter les IDocs en erreur depuis un report de monitoring ALV.

Projet réalisé en ABAP classique sur un practice system SAP Learning (S/4HANA), puis exporté avec [abapGit](https://abapgit.org).

## Flux

```mermaid
flowchart LR
    A[Système externe<br/>EXTSHOP38] -->|IDoc ZS46150_38_ORDERS01<br/>message ZS46150_38_ORD| B[Profil partenaire<br/>WE20]
    B --> C[Code de traitement<br/>ZO38]
    C --> D[FM<br/>Z_IDOC_INPUT_ZS46150_38_ORD]
    D --> E[Création de la<br/>commande client]
    D --> F[(Table de log<br/>ZS46150_38_LOG)]
    G[Report<br/>ZS46150_38_MONITOR] --> F
    G -->|Bouton Retraiter| H[RBDMANI2 / RBDAGAIE]
```

## Objets du dépôt

| Type | Objet | Rôle |
|---|---|---|
| Segment IDoc | `Z1S46150_38_HDR` | En-tête de commande |
| Segment IDoc | `Z1S46150_38_ITM` | Poste de commande |
| Type d'IDoc | `ZS46150_38_ORDERS01` | Type de base regroupant les segments |
| Domaine | `ZS46150_38_D_STATUS` | Valeurs de statut du traitement |
| Élément de données | `ZS46150_38_E_STATUS` | Statut de traitement |
| Table | `ZS46150_38_LOG` | Journal des IDocs traités |
| Function group | `ZS46150_38_FG` | Contient le module de traitement entrant |
| Function module | `Z_IDOC_INPUT_ZS46150_38_ORD` | Lit les segments, crée la commande, écrit le log |
| Report | `ZS46150_38_MONITOR` | Monitoring ALV avec bouton Retraiter (GUI status `ZMONITOR`) |
| Report | `ZS46150_38_SO_LIST` | Report d'échauffement : liste ALV de commandes clients |

## Monitoring et retraitement

Le report `ZS46150_38_MONITOR` affiche le journal des IDocs dans un ALV. Le bouton **Retraiter** relance le traitement de l'IDoc sélectionné selon son statut :

| Statut IDoc | Signification | Retraitement |
|---|---|---|
| 51 | Application document not posted | `RBDMANI2` |
| 69 | IDoc modifié | `RBDAGAIE` |

Scénarios testés : traitement réussi, IDoc en erreur, correction de l'IDoc puis retraitement réussi.

## Installation

1. Installer abapGit (version standalone `ZABAPGIT_STANDALONE`).
2. Créer un package local, par exemple `$ZS46150_38`.
3. Dans abapGit : **New Offline** sur ce package, puis **Import zip** avec l'archive du dépôt (ou **New Online** avec l'URL du dépôt).
4. Activer les objets importés.
5. Refaire le paramétrage ALE décrit ci-dessous : il n'est pas exporté par abapGit.

## Paramétrage ALE à refaire manuellement

| Transaction | Paramètre | Valeur |
|---|---|---|
| WE81 | Type de message | `ZS46150_38_ORD` |
| WE82 | Lien type de message ↔ type d'IDoc | `ZS46150_38_ORD` ↔ `ZS46150_38_ORDERS01`, release 816 |
| WE57 | Affectation du module de fonction | `Z_IDOC_INPUT_ZS46150_38_ORD` ↔ `ZS46150_38_ORDERS01` / `ZS46150_38_ORD`, sens entrant |
| BD51 | Caractéristiques du module entrant | `Z_IDOC_INPUT_ZS46150_38_ORD`, input type 1 |
| WE42 | Code de traitement entrant | `ZO38` → `Z_IDOC_INPUT_ZS46150_38_ORD` |
| BD54 | Système logique | `EXTSHOP38` |
| WE20 | Profil partenaire | Type LS, partenaire `EXTSHOP38`, paramètre entrant `ZS46150_38_ORD` avec le code `ZO38` (destinataire `T41CLNT400`, port `SAPT41`) |

## Données de test

| Donnée | Valeur |
|---|---|
| Client | `C615-B11` |
| Article | `T-D111` |
| Organisation commerciale / canal / division | `1010` / `10` / `00` |

Un IDoc de test peut être envoyé avec la transaction **WE19**, puis suivi dans **WE02** et dans le report `ZS46150_38_MONITOR`.

## Environnement

- SAP S/4HANA (practice system SAP Learning)
- ABAP classique : SE11, SE37, SE38, WE30, WE31, ALV
- Export : abapGit

## Auteur

Yassine ZOUGUARI — élève ingénieur en Management et Gouvernance des SI, ENSIASD Taroudant.
