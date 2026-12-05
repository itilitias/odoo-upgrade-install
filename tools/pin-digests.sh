#!/bin/sh
# Låser tredjeparts-images i docker-compose.yml til digest (SEC-006): postgres, caddy, cloudflared.
# Kjøres av utgiveren (ikke av kunder) ved hver utgivelse, med Docker som kan nå Docker Hub:
#
#   sh tools/pin-digests.sh            # skriver digest inn i docker-compose.yml
#   sh tools/pin-digests.sh --check    # bare viser hva som ville blitt endret (endrer ingenting)
#
# Etterpå: les «git diff», kjør en testinstallasjon, og commit. Bildene panel og worker (oup-*) låses ikke her;
# de har versjonerte tagger fra utgivelsen.
set -eu
FILE="${COMPOSE_FILE:-docker-compose.yml}"
CHECK=0; [ "${1:-}" = "--check" ] && CHECK=1
command -v docker >/dev/null 2>&1 || { echo "Trenger docker." >&2; exit 1; }

tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
changed=0
while IFS= read -r line; do
  case "$line" in
    *"image: postgres:"*|*"image: caddy:"*|*"image: cloudflare/cloudflared:"*)
      ref="${line#*image: }"
      base="${ref%%@*}"                       # fjern en eldre digest, behold taggen
      digest="$(docker buildx imagetools inspect "$base" --format '{{.Manifest.Digest}}' 2>/dev/null || true)"
      case "$digest" in
        sha256:*) new="${line%%image: *}image: ${base}@${digest}" ;;
        *) echo "Fikk ikke hentet digest for $base. Ingenting er endret." >&2; exit 1 ;;
      esac
      [ "$new" = "$line" ] || { changed=1; echo "$base -> $digest"; }
      printf '%s\n' "$new" >> "$tmp" ;;
    *) printf '%s\n' "$line" >> "$tmp" ;;
  esac
done < "$FILE"

if [ "$CHECK" = 1 ]; then [ "$changed" = 0 ] && echo "Alt er allerede låst til siste digest." || echo "(--check: ingenting skrevet)"; exit 0; fi
cat "$tmp" > "$FILE"
[ "$changed" = 0 ] && echo "Ingen endringer." || echo "Skrev $FILE. Les «git diff» før du committer."
