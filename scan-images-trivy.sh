#!/bin/sh
# Trivy-skanning av alle images som panelet bruker (fase 4). Kjøres på verten, som root, i mappa der panelet er installert:
#   sh scan-images-trivy.sh
# Krever at du er logget inn mot registeret først (for workerne og panelet):
#   docker login license.itilitilabs.com -u lisens        (lisensnøkkelen er passordet)
# Trivy kjøres som en container (aquasec/trivy), så ingenting installeres på verten. Resultatene havner i ./trivy-resultat/
# (JSON per image + oppsummering.txt). Skanningen leser bare imagene, den endrer ingenting.
set -u
OUT="$(pwd)/trivy-resultat"
mkdir -p "$OUT"
[ -f docker-compose.yml ] || { echo "Kjør scriptet i mappa der docker-compose.yml ligger (vanligvis /opt/odoo-upgrade)."; exit 1; }
command -v python3 >/dev/null || { echo "Trenger python3 for oppsummeringen."; exit 1; }
IMAGES=$( { docker compose config --images 2>/dev/null
            docker compose -f docker-compose.yml -f docker-compose.hardened.yml config --images 2>/dev/null
            docker images --format '{{.Repository}}:{{.Tag}}' | grep -E '^(oup-|axllent/mailpit)' ; } | sort -u | grep -v '<none>')
[ -n "$IMAGES" ] || { echo "Fant ingen images."; exit 1; }
CACHE=oup-trivy-cache
docker volume create "$CACHE" >/dev/null
: > "$OUT/oppsummering.txt"
for IMG in $IMAGES; do
  docker image inspect "$IMG" >/dev/null 2>&1 || docker pull -q "$IMG" >/dev/null 2>&1 || { echo "HOPPER OVER $IMG (finnes ikke, kunne ikke hentes)" | tee -a "$OUT/oppsummering.txt"; continue; }
  F="$OUT/$(echo "$IMG" | tr '/:@' '___').json"
  echo "Skanner $IMG ..."
  docker run --rm -v /var/run/docker.sock:/var/run/docker.sock:ro -v "$CACHE:/root/.cache" aquasec/trivy:latest \
    image --quiet --format json --scanners vuln "$IMG" > "$F" 2>"$OUT/trivy-feil.txt" || { echo "FEIL ved skanning av $IMG, se trivy-feil.txt" | tee -a "$OUT/oppsummering.txt"; continue; }
done
python3 - "$OUT" <<'PY' | tee -a "$OUT/oppsummering.txt"
import glob, json, sys, os
out = sys.argv[1]
print(f"{'IMAGE':<70} {'KRIT':>5} {'HØY':>5} {'m/fix K+H':>10}")
tot = [0, 0, 0]
detail = []
for f in sorted(glob.glob(out + "/*.json")):
    try:
        d = json.load(open(f))
    except Exception:
        continue
    c = h = fx = 0
    for r in d.get("Results") or []:
        for v in r.get("Vulnerabilities") or []:
            s = v.get("Severity")
            if s in ("CRITICAL", "HIGH"):
                c += s == "CRITICAL"; h += s == "HIGH"
                fixed = bool(v.get("FixedVersion"))
                fx += fixed
                detail.append((s, d.get("ArtifactName", os.path.basename(f)), v.get("PkgName"), v.get("InstalledVersion"), v.get("FixedVersion") or "-", v.get("VulnerabilityID")))
    print(f"{d.get('ArtifactName', os.path.basename(f)):<70} {c:>5} {h:>5} {fx:>10}")
    tot = [tot[0] + c, tot[1] + h, tot[2] + fx]
print(f"{'SUM':<70} {tot[0]:>5} {tot[1]:>5} {tot[2]:>10}")
print("\nKRITISKE OG HØYE (CVE-tabell):")
print(f"{'ALV':<9} {'IMAGE':<45} {'PAKKE':<28} {'INSTALLERT':<20} {'RETTET I':<20} CVE")
for s, img, pkg, inst, fix, cve in sorted(detail, key=lambda x: (x[0] != "CRITICAL", x[1], x[2] or "")):
    print(f"{s:<9} {img[-45:]:<45} {(pkg or '')[:28]:<28} {(inst or '')[:20]:<20} {fix[:20]:<20} {cve}")
PY
echo
echo "Ferdig. Full liste: $OUT/oppsummering.txt"
