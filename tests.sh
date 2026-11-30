#!/usr/bin/env bash
# tests.sh : « définition de terminé » du POP SAÉ 34.
#
# Tests boîte noire : le script interroge la pile depuis l'hôte, par les ports
# publiés (127.0.0.1), et lit l'état des conteneurs avec `docker compose`.
# Il ne lit aucune configuration : seul le comportement observable compte.
#
# Usage :
#   ./tests.sh                  les trois paliers
#   ./tests.sh 1                un seul palier (1, 2 ou 3 ; plusieurs possibles : ./tests.sh 1 3)
#   ./tests.sh --persistance    ajoute le test de persistance au palier 1
#                               (docker compose down SANS -v, puis up -d : la pile redémarre !)
#   ./tests.sh -C <dossier>     teste le projet Compose d'un autre dossier
#                               (équivalent : COMPOSE_DIR=<dossier> ./tests.sh)
#
# Variables lues dans .env (ou dans l'environnement, qui est prioritaire) :
#   RADIUS_SECRET, TEST_USER, TEST_PASSWORD
#
# Code de retour : 0 si tout le palier 1 est OK (ou, sans palier 1 demandé,
# si tous les tests lancés sont OK) ; 1 sinon ; 2 si les options sont invalides.
#
# Compatible Linux, macOS (bash 3.2) et Windows via WSL. Les outils de l'hôte
# (dig, radtest, python3/sntp/ntpdate, curl) servent s'ils existent ; sinon le
# script construit l'image de test sae34-tests (tests/Dockerfile) et l'utilise.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="${COMPOSE_DIR:-$SCRIPT_DIR}"
PALIERS=""
PERSISTANCE=0
CLIENT_IMAGE="sae34-tests"

usage() {
    sed -n '8,14p' "$SCRIPT_DIR/tests.sh" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
    case "$1" in
        1|2|3) PALIERS="$PALIERS $1" ;;
        --persistance) PERSISTANCE=1 ;;
        -C)
            if [ $# -lt 2 ]; then usage >&2; exit 2; fi
            PROJECT_DIR="$2"
            shift
            ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'Option inconnue : %s\n\n' "$1" >&2; usage >&2; exit 2 ;;
    esac
    shift
done
[ -n "$PALIERS" ] || PALIERS="1 2 3"
case "$PALIERS" in *1*) RUN1=1 ;; *) RUN1=0 ;; esac
case "$PALIERS" in *2*) RUN2=1 ;; *) RUN2=0 ;; esac
case "$PALIERS" in *3*) RUN3=1 ;; *) RUN3=0 ;; esac

cd "$PROJECT_DIR" 2>/dev/null || { printf 'Dossier introuvable : %s\n' "$PROJECT_DIR" >&2; exit 2; }

# ---------------------------------------------------------------------------
# Affichage et comptage
# ---------------------------------------------------------------------------
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    VERT="$(printf '\033[32m')"; ROUGE="$(printf '\033[31m')"; GRAS="$(printf '\033[1m')"; RAZ="$(printf '\033[0m')"
else
    VERT=""; ROUGE=""; GRAS=""; RAZ=""
fi

PALIER=1
OK1=0; TOT1=0; OK2=0; TOT2=0; OK3=0; TOT3=0

compter() { # $1 = 1 si le test est OK
    case "$PALIER" in
        1) TOT1=$((TOT1 + 1)); if [ "$1" = 1 ]; then OK1=$((OK1 + 1)); fi ;;
        2) TOT2=$((TOT2 + 1)); if [ "$1" = 1 ]; then OK2=$((OK2 + 1)); fi ;;
        3) TOT3=$((TOT3 + 1)); if [ "$1" = 1 ]; then OK3=$((OK3 + 1)); fi ;;
    esac
}
ok() { printf '  %s[OK]%s %s\n' "$VERT" "$RAZ" "$1"; compter 1; }
# ko <test> <indice> [sortie brute] : l'indice dit où chercher, la sortie aide au diagnostic.
ko() {
    printf '  %s[KO]%s %s\n' "$ROUGE" "$RAZ" "$1"
    printf '       → %s\n' "$2"
    if [ -n "${3:-}" ]; then
        printf '%s\n' "$3" | tr -d '\r' | grep -v '^[[:space:]]*$' | head -n 3 | sed 's/^/       | /'
    fi
    compter 0
}
titre() { printf '\n%s== %s ==%s\n' "$GRAS" "$1" "$RAZ"; }

# ---------------------------------------------------------------------------
# Variables du fichier .env (lu sans être exécuté : CRLF et guillemets tolérés)
# ---------------------------------------------------------------------------
valeur_env() {
    [ -f .env ] || return 0
    sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" .env | tail -n 1 | tr -d '\r' \
        | sed -e 's/^"\(.*\)"$/\1/' -e "s/^'\\(.*\\)'\$/\\1/"
}
RADIUS_SECRET="${RADIUS_SECRET:-$(valeur_env RADIUS_SECRET)}"
TEST_USER="${TEST_USER:-$(valeur_env TEST_USER)}"
TEST_PASSWORD="${TEST_PASSWORD:-$(valeur_env TEST_PASSWORD)}"

# ---------------------------------------------------------------------------
# Docker, Compose et image de test
# ---------------------------------------------------------------------------
DOCKER_OK=0
DOCKER_OS=""
if command -v docker >/dev/null 2>&1 && DOCKER_OS="$(docker info --format '{{.OperatingSystem}}' 2>/dev/null)"; then
    DOCKER_OK=1
fi

# Conteneur de test : réseau de l'hôte sous Linux ; sous Docker Desktop (macOS,
# Windows), le réseau « host » est celui de la VM : on vise alors
# host.docker.internal, qui renvoie vers la machine hôte.
case "$DOCKER_OS" in
    *"Docker Desktop"*) CLIENT_NET="bridge"; CLIENT_HOST="${TEST_HOST:-host.docker.internal}" ;;
    *) CLIENT_NET="host"; CLIENT_HOST="${TEST_HOST:-127.0.0.1}" ;;
esac

COMPOSE_OK=0
COMPOSE_ERR=""
if [ "$DOCKER_OK" = 1 ]; then
    if COMPOSE_ERR="$(docker compose config -q 2>&1)"; then COMPOSE_OK=1; fi
fi

# NTP : python3 de l'hôte (sauf macOS, où /usr/bin/python3 peut être un leurre
# qui ouvre une fenêtre d'installation), sinon sntp ou ntpdate.
OS_HOTE="$(uname -s 2>/dev/null)"
if [ "$OS_HOTE" != "Darwin" ] && command -v python3 >/dev/null 2>&1; then NTP_OUTIL="python3"
elif command -v sntp >/dev/null 2>&1; then NTP_OUTIL="sntp"
elif command -v ntpdate >/dev/null 2>&1; then NTP_OUTIL="ntpdate"
else NTP_OUTIL=""
fi

# Image de test nécessaire seulement si un outil manque sur l'hôte.
BESOIN_CLIENT=0
if [ "$RUN1" = 1 ]; then
    for t in dig radtest; do command -v "$t" >/dev/null 2>&1 || BESOIN_CLIENT=1; done
    [ -n "$NTP_OUTIL" ] || BESOIN_CLIENT=1
fi
if [ "$RUN3" = 1 ]; then command -v curl >/dev/null 2>&1 || BESOIN_CLIENT=1; fi

CLIENT_OK=0
CLIENT_ERR=""
if [ "$BESOIN_CLIENT" = 1 ]; then
    if [ "$DOCKER_OK" != 1 ]; then
        CLIENT_ERR="Docker ne répond pas : impossible d'utiliser l'image de test $CLIENT_IMAGE"
    elif docker image inspect "$CLIENT_IMAGE" >/dev/null 2>&1; then
        CLIENT_OK=1
    else
        printf 'Construction de l'"'"'image de test %s (une seule fois, 1 à 2 minutes)…\n' "$CLIENT_IMAGE"
        if CLIENT_ERR="$(docker build -q -t "$CLIENT_IMAGE" "$SCRIPT_DIR/tests" 2>&1)"; then
            CLIENT_OK=1
        else
            CLIENT_ERR="échec de « docker build $SCRIPT_DIR/tests » : $(printf '%s\n' "$CLIENT_ERR" | tail -n 1)"
        fi
    fi
fi

# conteneur <commande> <args…> : lance l'outil dans l'image de test.
conteneur() {
    if [ "$CLIENT_OK" = 1 ]; then
        # timeout : radtest seul insiste 30 s quand personne ne répond.
        docker run --rm --network "$CLIENT_NET" "$CLIENT_IMAGE" timeout 20 "$@"
    else
        printf '%s absent de l'"'"'hôte ; %s\n' "$1" "${CLIENT_ERR:-image de test indisponible}"
        return 127
    fi
}
# outil <commande> <args…> : lance l'outil de l'hôte, sinon celui de l'image de test.
outil() {
    if command -v "$1" >/dev/null 2>&1; then
        "$@"
    else
        conteneur "$@"
    fi
}
# cible <commande> : adresse de la pile vue par cet outil (hôte ou conteneur de test).
cible() {
    if command -v "$1" >/dev/null 2>&1; then echo 127.0.0.1; else echo "$CLIENT_HOST"; fi
}

# statut <service> : colonne STATUS de `docker compose ps` (vide si absent).
statut() {
    [ "$COMPOSE_OK" = 1 ] || return 0
    docker compose ps -a --format '{{.Status}}' "$1" 2>/dev/null | head -n 1
}
# indice <texte> : le texte si `docker compose` lit le projet, sinon l'indice
# qui explique pourquoi il ne le lit pas.
indice() {
    if [ "$COMPOSE_OK" = 1 ]; then
        echo "$1"
    elif [ "$DOCKER_OK" != 1 ]; then
        echo "Docker ne répond pas : Docker Desktop / le démon docker est-il lancé ?"
    else
        echo "docker compose config échoue : compléter les ??? du docker-compose.yml et créer .env"
    fi
}

# ---------------------------------------------------------------------------
printf '%sSAÉ 34 · tests boîte noire du POP%s\n' "$GRAS" "$RAZ"
printf 'Projet : %s\n' "$PWD"
[ -f .env ] || printf 'Attention : pas de fichier .env ici (cp .env.example .env).\n'
if [ "$DOCKER_OK" != 1 ]; then
    printf 'Attention : Docker ne répond pas ; les tests liés aux conteneurs seront KO.\n'
elif [ "$COMPOSE_OK" != 1 ]; then
    printf 'Attention : « docker compose config » échoue, état et journaux des conteneurs illisibles :\n'
    printf '%s\n' "$COMPOSE_ERR" | head -n 2 | sed 's/^/  | /'
else
    # Laisse aux healthchecks le temps de passer de « starting » à « healthy » (60 s max).
    for _ in $(seq 1 30); do
        docker compose ps --format '{{.Status}}' 2>/dev/null | grep -q 'starting' || break
        sleep 2
    done
fi
[ -z "$CLIENT_ERR" ] || printf 'Attention : %s\n' "$CLIENT_ERR"

# radtest_sortie <utilisateur> <mot de passe>
radtest_sortie() { outil radtest "$1" "$2" "$(cible radtest)" 0 "$RADIUS_SECRET" 2>&1; }
# Réponse RADIUS attendue : « Received Access-Accept » / « Received Access-Reject ».
IPV4='[0-9]+(\.[0-9]+){3}'

# Requête SNTP minimale (48 octets) : vérifie qu'un serveur répond, sans exiger
# qu'il soit déjà synchronisé (juste après le démarrage, il ne l'est pas).
NTP_PY='
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(2)
d = b""
for _ in range(3):
    try:
        s.sendto(b"\x1b" + 47 * b"\0", (sys.argv[1], 123))
        d = s.recvfrom(512)[0]
        break
    except OSError as e:
        err = e
if len(d) < 48:
    print("pas de réponse NTP de %s:123/udp (%s)" % (sys.argv[1], err))
    sys.exit(1)
li, strate = d[0] >> 6, d[1]
print("strate %d%s" % (strate, " (pas encore synchronisé)" if li == 3 else ""))
'

# ===========================================================================
if [ "$RUN1" = 1 ]; then
    PALIER=1
    titre "Palier 1 · Socle (obligatoire)"

    # --- NTP ---------------------------------------------------------------
    case "$NTP_OUTIL" in
        python3) out="$(python3 -c "$NTP_PY" 127.0.0.1 2>&1)"; rc=$? ;;
        sntp) out="$(sntp 127.0.0.1 2>&1)"; rc=$? ;;
        ntpdate) out="$(ntpdate -q 127.0.0.1 2>&1)"; rc=$? ;;
        *) out="$(conteneur python3 -c "$NTP_PY" "$CLIENT_HOST" 2>&1)"; rc=$? ;;
    esac
    if [ "$rc" -eq 0 ]; then
        ok "NTP : réponse sur 127.0.0.1:123/udp ($(printf '%s\n' "$out" | tail -n 1))"
    else
        ko "NTP : pas de réponse sur 127.0.0.1:123/udp" \
           "le conteneur ntp tourne-t-il ? port 123/udp publié ? chrony.conf autorise-t-il les clients ?" "$out"
    fi

    # --- DNS récursif ----------------------------------------------------------
    out="$(outil dig "@$(cible dig)" +time=2 +tries=2 google.fr A 2>&1)"
    if printf '%s\n' "$out" | grep -q 'status: NOERROR' \
        && printf '%s\n' "$out" | grep -Eq "[[:space:]]IN[[:space:]]+A[[:space:]]+$IPV4"; then
        ok "DNS récursif : google.fr -> $(printf '%s\n' "$out" | grep -Eo "[[:space:]]A[[:space:]]+$IPV4" | head -n 1 | awk '{print $2}')"
    else
        ko "DNS récursif : dig @127.0.0.1 google.fr sans réponse NOERROR + A" \
           "le conteneur dns tourne-t-il ? port publié sur 127.0.0.1:53 ? récursion autorisée pour les clients ?" "$out"
    fi

    # --- DNS faisant autorité : zone sae34.lan --------------------------------
    out="$(outil dig "@$(cible dig)" +short +time=2 +tries=2 radius.sae34.lan A 2>&1)"
    if printf '%s\n' "$out" | grep -Eq "^$IPV4\$"; then
        ok "DNS zone sae34.lan : radius.sae34.lan -> $(printf '%s\n' "$out" | head -n 1)"
    else
        ko "DNS zone sae34.lan : radius.sae34.lan non résolu" \
           "zone sae34.lan déclarée et chargée sans erreur ? enregistrement radius présent ? (docker compose logs dns)" "$out"
    fi

    # --- PostgreSQL ------------------------------------------------------------
    st="$(statut postgres)"
    case "$st" in
        Up*unhealthy*|Up*starting*|"")
            ko "PostgreSQL : conteneur postgres ${st:-absent}" \
               "$(indice "POSTGRES_PASSWORD défini dans .env ? healthcheck pg_isready ? (docker compose logs postgres)")" ;;
        Up*healthy*) ok "PostgreSQL : conteneur postgres $st" ;;
        *) ko "PostgreSQL : conteneur postgres $st" \
              "le conteneur doit tourner et être (healthy) : docker compose logs postgres" ;;
    esac

    # --- RADIUS ----------------------------------------------------------------
    if [ -z "$TEST_USER" ] || [ -z "$TEST_PASSWORD" ] || [ -z "$RADIUS_SECRET" ]; then
        ko "RADIUS : compte de test inconnu" "définir RADIUS_SECRET, TEST_USER et TEST_PASSWORD dans .env (voir .env.example)"
        ko "RADIUS : mauvais mot de passe refusé (non testé)" "définir RADIUS_SECRET, TEST_USER et TEST_PASSWORD dans .env"
    else
        out="$(radtest_sortie "$TEST_USER" "$TEST_PASSWORD")"
        if printf '%s' "$out" | grep -q "Access-Accept"; then
            ok "RADIUS : radtest $TEST_USER -> Access-Accept"
        else
            ko "RADIUS : radtest $TEST_USER sans Access-Accept" \
               "radius tourne-t-il (1812/udp) ? même RADIUS_SECRET des deux côtés ? le compte $TEST_USER existe-t-il dans la base ? (docker compose logs radius)" \
               "$(printf '%s\n' "$out" | grep -E 'Received|No reply|absent|Error|error' )"
        fi
        out="$(radtest_sortie "$TEST_USER" "${TEST_PASSWORD}-faux")"
        if printf '%s' "$out" | grep -q "Access-Reject"; then
            ok "RADIUS : mauvais mot de passe -> Access-Reject"
        elif printf '%s' "$out" | grep -q "Access-Accept"; then
            ko "RADIUS : mauvais mot de passe accepté (Access-Accept)" \
               "tout le monde entre : le mot de passe doit être vérifié dans la base"
        else
            ko "RADIUS : mauvais mot de passe sans Access-Reject" \
               "le serveur RADIUS ne répond pas : voir le test précédent" \
               "$(printf '%s\n' "$out" | grep -E 'Received|No reply|absent|Error|error' )"
        fi
    fi
fi

# ===========================================================================
if [ "$RUN2" = 1 ]; then
    PALIER=2
    titre "Palier 2 · VPN"

    st="$(statut vpn)"
    case "$st" in
        Up*) ok "VPN : conteneur vpn $st" ;;
        "") ko "VPN : conteneur vpn absent" \
               "$(indice "docker compose up -d --build vpn, puis docker compose logs vpn")" ;;
        *) ko "VPN : conteneur vpn $st" \
              "cap_add et /dev/net/tun corrects ? OpenVPN au premier plan ? (docker compose logs vpn)" ;;
    esac

    # Journaux lus seulement si le conteneur tourne : ceux d'un conteneur arrêté
    # peuvent contenir la ligne d'un démarrage précédent.
    trouve=0
    case "$st" in
        Up*)
            # OpenVPN met quelques secondes à démarrer : jusqu'à 20 s d'attente.
            for _ in 1 2 3 4 5 6 7 8 9 10; do
                if docker compose logs vpn 2>/dev/null | grep -q "Initialization Sequence Completed"; then trouve=1; break; fi
                sleep 2
            done
            ;;
    esac
    if [ "$trouve" = 1 ]; then
        ok "VPN : « Initialization Sequence Completed » dans les journaux"
    else
        ko "VPN : OpenVPN n'a pas terminé son initialisation" \
           "$(indice "conteneur vpn démarré ? certificats et clés présents ? server.conf valide ? (docker compose logs vpn)")" \
           "$(if [ "$COMPOSE_OK" = 1 ]; then docker compose logs --tail=3 vpn 2>&1; fi)"
    fi
fi

# ===========================================================================
if [ "$RUN3" = 1 ]; then
    PALIER=3
    titre "Palier 3 · MCP (bonus)"

    MCP_URL="http://$(cible curl):8000/mcp"
    MCP_SID=""
    # mcp_post <json> : requête JSON-RPC ; affiche en-têtes HTTP puis corps
    # (le corps est du JSON ou un flux SSE « data: {…} » : les grep marchent sur les deux).
    mcp_post() {
        if [ -n "$MCP_SID" ]; then
            outil curl -sS -m 30 -D - -H 'Content-Type: application/json' \
                -H 'Accept: application/json, text/event-stream' \
                -H "Mcp-Session-Id: $MCP_SID" -d "$1" "$MCP_URL" 2>&1
        else
            outil curl -sS -m 30 -D - -H 'Content-Type: application/json' \
                -H 'Accept: application/json, text/event-stream' -d "$1" "$MCP_URL" 2>&1
        fi
    }

    out="$(mcp_post '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"tests.sh","version":"1.0"}}}')"
    if printf '%s' "$out" | grep -q '"serverInfo"'; then
        MCP_SID="$(printf '%s\n' "$out" | tr -d '\r' | awk 'tolower($1) == "mcp-session-id:" { print $2; exit }')"
        ok "MCP : initialize sur http://127.0.0.1:8000/mcp${MCP_SID:+ (session $MCP_SID)}"
        mcp_post '{"jsonrpc":"2.0","method":"notifications/initialized"}' >/dev/null

        out="$(mcp_post '{"jsonrpc":"2.0","id":2,"method":"tools/list"}')"
        manque=""
        for t in dns_resolve ntp_status radius_test radius_list_users radius_add_user; do
            printf '%s' "$out" | grep -Eq "\"name\"[[:space:]]*:[[:space:]]*\"$t\"" || manque="$manque $t"
        done
        if [ -z "$manque" ]; then
            ok "MCP : tools/list contient les 5 outils"
        else
            ko "MCP : tools/list, outil(s) manquant(s) :$manque" \
               "chaque outil est-il une fonction décorée par @mcp.tool() dans server.py ? image reconstruite (--build) ?"
        fi

        out="$(mcp_post '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"dns_resolve","arguments":{"name":"radius.sae34.lan"}}}')"
        if printf '%s' "$out" | grep -Eq '"isError"[[:space:]]*:[[:space:]]*true' \
            || printf '%s' "$out" | grep -q ';;' \
            || ! printf '%s' "$out" | grep -Eq "$IPV4"; then
            ko "MCP : dns_resolve(radius.sae34.lan) sans adresse" \
               "dig est-il installé dans l'image mcp ? interroge-t-il le service dns (@dns) ?" \
               "$(printf '%s\n' "$out" | grep -E '^(data:|\{)')"
        else
            ok "MCP : dns_resolve(radius.sae34.lan) renvoie une adresse"
        fi
    else
        ko "MCP : initialize impossible sur http://127.0.0.1:8000/mcp" \
           "le conteneur mcp tourne-t-il ? port publié sur 127.0.0.1:8000 ? serveur à l'écoute sur 0.0.0.0, transport streamable-http ?" "$out"
        ko "MCP : tools/list (non testé)" "initialize doit d'abord réussir"
        ko "MCP : dns_resolve (non testé)" "initialize doit d'abord réussir"
    fi
fi

# ===========================================================================
# Persistance : en dernier, car elle redémarre toute la pile. Compte dans le palier 1.
if [ "$RUN1" = 1 ] && [ "$PERSISTANCE" = 1 ]; then
    PALIER=1
    titre "Palier 1 · Persistance (docker compose down puis up, SANS -v)"
    if [ "$COMPOSE_OK" != 1 ]; then
        ko "Persistance : non testée" "$(indice "")"
    elif [ -z "$TEST_USER" ] || [ -z "$TEST_PASSWORD" ] || [ -z "$RADIUS_SECRET" ]; then
        ko "Persistance : non testée" "définir RADIUS_SECRET, TEST_USER et TEST_PASSWORD dans .env"
    else
        printf '  (redémarrage de la pile, jusqu'"'"'à 2 minutes…)\n'
        docker compose down >/dev/null 2>&1
        if out="$(docker compose up -d 2>&1)"; then
            # Attente : postgres (healthy) et radius démarrés, puis RADIUS répond (90 s max).
            for _ in $(seq 1 45); do
                case "$(statut postgres)" in Up*"(healthy)"*) break ;; esac
                sleep 2
            done
            for _ in 1 2 3 4 5 6 7 8 9 10; do
                out="$(radtest_sortie "$TEST_USER" "$TEST_PASSWORD")"
                printf '%s' "$out" | grep -q "Access-Accept" && break
                sleep 2
            done
            if printf '%s' "$out" | grep -q "Access-Accept"; then
                ok "Persistance : $TEST_USER accepté après down/up (volume pg-data)"
            else
                ko "Persistance : $TEST_USER refusé après down/up" \
                   "la base est-elle dans le volume pg-data (/var/lib/postgresql) ? le compte est-il créé dans la base ?" \
                   "$(printf '%s\n' "$out" | grep -E 'Received|No reply|absent|Error|error')"
            fi
        else
            ko "Persistance : la pile ne redémarre pas" "lire l'erreur de docker compose up -d" "$out"
        fi
    fi
fi

# ===========================================================================
titre "Bilan"
[ "$RUN1" = 1 ] && printf 'Palier 1 (socle) : %d/%d\n' "$OK1" "$TOT1"
[ "$RUN2" = 1 ] && printf 'Palier 2 (VPN) : %d/%d\n' "$OK2" "$TOT2"
[ "$RUN3" = 1 ] && printf 'Palier 3 (MCP, bonus) : %d/%d\n' "$OK3" "$TOT3"
[ "$RUN1" = 1 ] && [ "$PERSISTANCE" != 1 ] && printf '(persistance non testée : ./tests.sh --persistance)\n'

if [ "$RUN1" = 1 ]; then
    [ "$TOT1" -gt 0 ] && [ "$OK1" -eq "$TOT1" ]
else
    [ $((OK2 + OK3)) -eq $((TOT2 + TOT3)) ]
fi
