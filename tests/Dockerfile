# Image « client de test » utilisée par tests.sh quand l'hôte n'a pas les outils
# (dig, radtest, python3). Elle ne fait pas partie du POP : ne pas l'ajouter
# au docker-compose.yml. Construite automatiquement par tests.sh (image sae34-tests).
FROM debian:trixie-slim

# bind9-dnsutils : dig ; freeradius-utils : radtest ;
# python3-minimal : requête NTP (SNTP) ; curl : requêtes HTTP vers le serveur MCP.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
        bind9-dnsutils freeradius-utils python3-minimal curl ca-certificates \
 && rm -rf /var/lib/apt/lists/*
