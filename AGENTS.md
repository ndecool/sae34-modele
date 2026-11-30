# Règles du projet SAÉ 34 — POP conteneurisé

Ce dépôt construit un POP de FAI (NTP, DNS, VPN, PostgreSQL, RADIUS, MCP) avec Docker Compose.
Tout agent de code (Claude Code, Codex, Copilot…) doit respecter ces règles.

## Contraintes techniques
- Chaque image commence par `FROM debian:trixie-slim`. Aucune image toute prête (`postgres`, `bind9`, `freeradius/*`…).
- Les services s'installent avec `apt-get` et se configurent à la main (fichiers de ce dépôt).
- Chaque service tourne au premier plan, en PID 1, avec un `CMD`/`ENTRYPOINT` en forme exec (`["…"]`).
  Un script d'entrée doit finir par `exec <service>`.
- Les services se joignent par leur nom de service Compose (`postgres`, `dns`…), jamais par `localhost`.
- Noms imposés : services `ntp`, `dns`, `vpn`, `postgres`, `radius`, `mcp` ; réseau `pop-net` ; volume `pg-data`.
- Fins de ligne LF pour les scripts et configurations (voir `.gitattributes`).

## Secrets
- Les secrets vivent dans `.env` (ignoré par git). Ne jamais les écrire en dur ni les commiter.
- Toute nouvelle variable va aussi dans `.env.example`, avec une valeur factice.

## Méthode de travail
- Une modification à la fois, puis `docker compose up -d --build` et `./tests.sh`.
- Ne jamais modifier `tests.sh` ni `tests/` pour faire passer un test : corriger la pile.
- Ne jamais déclarer une tâche terminée si `./tests.sh` affiche un `KO` sur le palier visé.
- Expliquer chaque modification (quel fichier, quoi, pourquoi) : les étudiants doivent pouvoir la justifier à l'oral.
- Ne jamais supprimer un volume (`docker compose down -v`) sans l'accord de l'utilisateur : la base RADIUS y vit.
