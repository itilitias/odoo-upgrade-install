#!/bin/sh
# Lager og signerer SHA256SUMS for filene installerne henter (SEC-002). Utgiver kjører dette etter hver endring i filene
# og committer SHA256SUMS og SHA256SUMS.sig sammen med dem. Uten ny signatur stopper installasjonen.
#
#   sh tools/sign-release.sh /sti/til/oup-release-key        # signerer (spør om passfrase hvis nøkkelen har en)
#   sh tools/sign-release.sh --check                          # sjekker at SHA256SUMS stemmer med filene (uten nøkkel)
#   sh tools/sign-release.sh --verify <oup-release-key.pub>   # sjekker signaturen mot en offentlig nøkkel
#
# Nøkkelen lages én gang:  ssh-keygen -t ed25519 -f oup-release-key -C oup-release
# Den offentlige nøkkelen («ssh-ed25519 AAAA…», uten kommentar) settes i OUP_SIGNER_PUBKEY i install.sh og $SignerPubKey i install.ps1.
set -eu
cd "$(dirname "$0")/.."
FILES="docker-compose.yml uninstall.sh uninstall.ps1 .env.example .env.example.en install.sh install.ps1"
NS=oup-install

sums() { for f in $FILES; do [ -f "$f" ] && { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$f"; else shasum -a 256 "$f"; fi; }; done; }

case "${1:-}" in
  --check)
    sums > /tmp/oup-sums.$$
    cmp -s /tmp/oup-sums.$$ SHA256SUMS && { rm -f /tmp/oup-sums.$$; echo "OK: SHA256SUMS stemmer med filene."; exit 0; }
    rm -f /tmp/oup-sums.$$; echo "FEIL: SHA256SUMS er utdatert. Kjør sign-release.sh med nøkkelen." >&2; exit 1 ;;
  --verify)
    [ -n "${2:-}" ] || { echo "Bruk: $0 --verify oup-release-key.pub" >&2; exit 2; }
    t="$(mktemp)"; printf 'oup-release %s\n' "$(cut -d' ' -f1,2 "$2")" > "$t"
    ssh-keygen -Y verify -f "$t" -I oup-release -n "$NS" -s SHA256SUMS.sig < SHA256SUMS; r=$?; rm -f "$t"; exit $r ;;
  ""|-*) echo "Bruk: $0 <privatnøkkel> | --check | --verify <offentlig nøkkel>" >&2; exit 2 ;;
esac
sums > SHA256SUMS
rm -f SHA256SUMS.sig
ssh-keygen -Y sign -f "$1" -n "$NS" SHA256SUMS
echo "Signert. Commit SHA256SUMS og SHA256SUMS.sig sammen med endringene."
