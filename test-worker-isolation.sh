#!/bin/sh
# Praktisk isolasjonsprøve av workeren (SEC-011/018). Kjøres på verten, som root, i mappa der panelet er installert
# (der docker-compose.yml ligger):
#   sudo sh test-worker-isolation.sh            (prøver worker-19; velg annen med: sudo sh test-worker-isolation.sh 18)
# Kopierer prøven inn i worker-containeren og kjører den der. Prøven lager to egne testjobber og fjerner dem igjen.
# Den rører ikke ekte jobber eller kundedata.
set -u
V="${1:-19}"
DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR" || exit 1
[ -f docker-compose.yml ] || { echo "Kjør scriptet i mappa der docker-compose.yml ligger (vanligvis /opt/odoo-upgrade)."; exit 1; }
CID=$(docker compose ps -q "worker-$V" 2>/dev/null)
[ -n "$CID" ] || { echo "Fant ikke en kjørende worker-$V. Start den først: docker compose up -d worker-$V"; exit 1; }
[ -f "$DIR/test-worker-isolation.py" ] || { echo "Mangler test-worker-isolation.py i samme mappe."; exit 1; }
docker cp "$DIR/test-worker-isolation.py" "$CID:/tmp/test-worker-isolation.py" || exit 1
docker exec -u 0 "$CID" python /tmp/test-worker-isolation.py
RC=$?
docker exec -u 0 "$CID" rm -f /tmp/test-worker-isolation.py >/dev/null 2>&1
exit $RC
