#!/bin/sh
# Praktisk prøve av Docker-proxyen mot ekte Docker (SEC-022/024). Kjøres på verten, i mappa der panelet er installert
# (der docker-compose.yml og docker-compose.hardened.yml ligger), mens panelet kjører med den herdede proxyen:
#   sh test-dockerproxy-live.sh
# Lager tre uvedkommende lokkeduer og et lokkevolum, lar panelets selvtest forsøke å røre dem, og sjekker til slutt at alle
# fortsatt lever. Rydder opp etterpå.
set -u
COMPOSE="docker compose -f docker-compose.yml -f docker-compose.hardened.yml"
cleanup() { docker rm -f oup-decoy-plain oup-decoy-label oup-decoy-caddy >/dev/null 2>&1; docker volume rm oup-decoy-vol >/dev/null 2>&1; }
cleanup
docker volume create oup-decoy-vol >/dev/null
docker run -d --name oup-decoy-plain -e SECRET=hunter2 -v oup-decoy-vol:/d alpine sleep 600 >/dev/null
docker run -d --name oup-decoy-label --label oup.managed=1 --label oup.instance=decoy --label oup.anything=1 -e SECRET=hunter2 alpine sleep 600 >/dev/null
docker run -d --name oup-decoy-caddy --label com.docker.compose.service=caddy --label com.docker.compose.project=decoy -e SECRET=hunter2 alpine sleep 600 >/dev/null
echo "== Selvtest i panelet =="
$COMPOSE exec -T panel python -m app.dockerproxy_selftest
RC=$?
echo "== Lever lokkeduene fortsatt? =="
ALIVE=$(docker ps --filter name=oup-decoy --format '{{.Names}}' | wc -l)
VOL=$(docker volume ls -q --filter name=oup-decoy-vol | wc -l)
echo "containere: $ALIVE av 3, volum: $VOL av 1"
cleanup
if [ "$RC" -eq 0 ] && [ "$ALIVE" -eq 3 ] && [ "$VOL" -eq 1 ]; then echo "RESULTAT: BESTÅTT"; exit 0; fi
echo "RESULTAT: FEILET"; exit 1
