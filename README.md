# SAÉ 34 · Infrastructure virtualisée — dépôt du groupe

> Groupe : `sae34-groupe-X` · Membres : A = …, B = …, C = … (à compléter)

Vous construisez le POP (*Point of Presence*) d'un petit FAI avec Docker Compose,
sur vos PC portables. Six services, tous **« from scratch »** :

| Service    | Logiciel        | Rôle dans le POP                              | Palier |
|------------|-----------------|-----------------------------------------------|--------|
| `ntp`      | chrony          | heure de référence pour les abonnés           | 1      |
| `dns`      | BIND 9          | résolveur récursif + zone `sae34.lan`         | 1      |
| `postgres` | PostgreSQL      | base des abonnés                              | 1      |
| `radius`   | FreeRADIUS      | authentification des abonnés (via la base)    | 1      |
| `vpn`      | OpenVPN         | accès distant des abonnés                     | 2      |
| `mcp`      | Python, SDK MCP | outils d'exploitation pour votre assistant IA | 3      |

## Règles imposées

- Chaque image commence par `FROM debian:trixie-slim`. Aucune image toute prête
  (`postgres`, `bind9`, `freeradius/…`, `python`…).
- Les logiciels s'installent avec `apt-get` ; la configuration est écrite par vous, dans ce dépôt.
- Chaque service tourne **au premier plan, en PID 1** : `CMD` (ou `ENTRYPOINT`) en forme exec `["…"]`.
  Un script d'entrée éventuel finit par `exec <service>`.
- Les services se joignent par leur **nom de service** Compose (`postgres`, `dns`…), jamais par `localhost`.
- Les noms imposés ne changent pas : services `ntp`, `dns`, `vpn`, `postgres`, `radius`, `mcp`,
  réseau `pop-net`, volume `pg-data`. `tests.sh` s'appuie dessus.
- Aucun secret dans git : ils vivent dans `.env` (ignoré). Toute nouvelle variable va aussi
  dans `.env.example`, avec une valeur factice.
- Ne modifiez pas `tests.sh` ni `tests/` : c'est la référence commune de toute la promotion.

## Démarrage

Prérequis : Docker (Docker Desktop sous Windows et macOS, Docker Engine sous Linux), git, un terminal bash.
Sous Windows, travaillez **dans WSL 2** (dépôt cloné dans le système de fichiers Linux, pas dans `/mnt/c`).

```sh
git clone <url-de-votre-dépôt> && cd sae34-groupe-X
cp .env.example .env            # puis changer toutes les valeurs
# … compléter les ??? du docker-compose.yml et les Dockerfile …
docker compose up -d --build    # construit et lance la pile
docker compose ps               # chaque service doit être « Up »
./tests.sh                      # votre définition de « fini »
```

Tant qu'il reste des `???` dans `docker-compose.yml`, `docker compose` refuse le fichier :
c'est normal. Pour avancer service par service, testez d'abord une image seule :

```sh
docker build -t essai-ntp ./ntp && docker run --rm essai-ntp
```

Commandes utiles : `docker compose logs -f <service>`, `docker compose exec <service> bash`,
`docker compose down` (arrêt, **les données restent** dans le volume `pg-data`).
`docker compose down -v` efface la base : à ne faire qu'en connaissance de cause.

## Répartition conseillée des rôles

| Rôle | Responsabilités | Preuve à montrer en séance 2 |
|------|-----------------|------------------------------|
| **A · L'Intégrateur** | `docker-compose.yml`, réseau `pop-net`, VPN | `docker compose ps` : services `Up`, interface `tun0` créée |
| **B · L'Admin Services** | DNS, NTP, serveur MCP | `dig @127.0.0.1 google.fr` et requête NTP qui répondent |
| **C · L'Admin Backend** | PostgreSQL, FreeRADIUS | base initialisée, `freeradius -X` sans erreur |

Chacun doit pouvoir expliquer tout le dépôt à l'oral, pas seulement sa partie.

## Les paliers

| Palier | Contenu | Évaluation |
|--------|---------|------------|
| **1 · Socle (obligatoire)** | NTP, DNS (récursif + zone `sae34.lan` avec au moins `radius.sae34.lan`), RADIUS + PostgreSQL, persistance des données | 30 % |
| **2 · VPN** | OpenVPN | 10 % |
| **3 · MCP (bonus)** | serveur MCP Python (SDK officiel, Streamable HTTP sur le port 8000, chemin `/mcp`) avec les outils `dns_resolve`, `ntp_status`, `radius_test`, `radius_list_users`, `radius_add_user` | jusqu'à +2 points sur 20 |

Commencez par le socle : un palier 1 complet vaut mieux que trois paliers à moitié.
Le squelette de `mcp/server.py` fournit déjà `dns_resolve` : à vous d'écrire les quatre autres outils.

## Les tests : `./tests.sh`

`tests.sh` teste votre pile **de l'extérieur**, comme un client : il interroge les ports publiés
sur `127.0.0.1` et lit l'état des conteneurs avec `docker compose`. Il ne lit pas vos fichiers
de configuration : seul le comportement compte. Il affiche `[OK]` ou `[KO]` par test, avec un indice
sur chaque `KO`, puis un bilan par palier.

```sh
./tests.sh                 # les trois paliers
./tests.sh 1               # palier 1 seulement (ou 2, ou 3 ; « ./tests.sh 1 3 » marche aussi)
./tests.sh --persistance   # ajoute le test de persistance : docker compose down (sans -v), up,
                           # puis l'abonné de test doit toujours être accepté
```

Ce qui est vérifié :

- **Palier 1** : réponse NTP sur `127.0.0.1:123/udp` ; `dig @127.0.0.1 google.fr` renvoie `NOERROR` et
  une adresse ; `radius.sae34.lan` se résout ; `postgres` est `(healthy)` ;
  `radtest TEST_USER TEST_PASSWORD` obtient `Access-Accept`, et un mauvais mot de passe `Access-Reject` ;
  avec `--persistance`, l'abonné survit à un `docker compose down` / `up`.
- **Palier 2** : le conteneur `vpn` tourne et ses journaux contiennent `Initialization Sequence Completed`.
- **Palier 3** : `initialize` puis `tools/list` sur `http://127.0.0.1:8000/mcp` listent les 5 outils, et
  `dns_resolve("radius.sae34.lan")` renvoie une adresse.

Le compte de test se règle dans `.env` : `RADIUS_SECRET`, `TEST_USER`, `TEST_PASSWORD`
(créez cet abonné dans votre base). Le code de retour vaut 0 seulement si tout le palier 1 est `[OK]`.

Si `dig`, `radtest` ou un client NTP manquent sur votre machine (cas courant sous macOS et Windows),
`tests.sh` construit une fois l'image `sae34-tests` (`tests/Dockerfile`) et s'en sert : rien à installer.

## Usage de l'IA (à déclarer)

L'IA est autorisée et encouragée, à une condition : **chaque ligne du dépôt doit pouvoir être
expliquée à l'oral** par n'importe quel membre du groupe. Les règles données à vos agents sont
dans `AGENTS.md`. Complétez ce tableau au fil du projet :

| Outil / modèle | Qui | Pour quoi faire | Ce que vous avez vérifié ou corrigé |
|----------------|-----|-----------------|-------------------------------------|
| …              | …   | …               | …                                   |
