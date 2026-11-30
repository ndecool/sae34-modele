# Serveur NTP (chrony) « from scratch » sur Debian trixie : exemple vu en cours.
FROM debian:trixie-slim

RUN apt-get update \
 && apt-get install -y --no-install-recommends chrony \
 && rm -rf /var/lib/apt/lists/*

COPY chrony.conf /etc/chrony/chrony.conf

# -d : premier plan (PID 1) ; -x : ne touche pas à l'horloge de l'hôte.
CMD ["chronyd", "-d", "-x"]
