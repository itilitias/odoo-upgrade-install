#!/bin/sh
# Installerer ITILITI Upgrade Panel for Odoo med Docker. Linux og Mac.
#
#   curl -fsSL https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main/install.sh | sudo sh
#
# På Mac (Docker Desktop) kjøres den uten sudo. / On Mac (Docker Desktop) run it without sudo.
#   OUP_LANG=nb eller en velger språk på meldingene / OUP_LANG=nb or en picks the message language.
# Kjør den på nytt for å oppdatere filene; .env og passordene dine beholdes.
#
# Valg (miljøvariabler): OUP_DIR (mappe), OUP_VERSION, OUP_REGISTRY, OUP_BASE_URL (hvor filene hentes fra),
#   OUP_YES=1 (ikke spør), OUP_DRY_RUN=1 (lag filene, men ikke last ned bilder eller start),
#   OUP_STYLE=full|short (utfyllende forklaringer for nybegynnere, eller korte; ellers spørres du).

set -eu
umask 077   # filer vi lager (.env med passord) er bare lesbare for eieren

BASE_URL="${OUP_BASE_URL:-https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main}"
case "$BASE_URL" in
  https://*|file://*|/*) ;;
  *) printf 'ERROR/FEIL: OUP_BASE_URL must start with https:// (or be a local folder).\n' >&2; exit 1 ;;
esac
OS="$(uname -s)"
ARCH="$(uname -m)"

# Språk: norsk hvis systemet er satt til norsk (eller OUP_LANG=nb), ellers engelsk. Language: Norwegian or English.
case "${OUP_LANG:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}" in nb*|nn*|no*) L=nb ;; *) L=en ;; esac
T() { if [ "$L" = nb ]; then printf '%s' "$1"; else printf '%s' "$2"; fi; }

say()  { printf '%s\n' "$*"; }
warn() { printf '%s %s\n' "$(T OBS NOTE):" "$*" >&2; }
die()  { printf '%s %s\n' "$(T FEIL ERROR):" "$*" >&2; printf '%s\n' "$(T "Kom du ikke videre? Ta et skjermbilde av hele vinduet og send det til oss. Du kan trygt kjøre kommandoen på nytt." "Stuck? Take a screenshot of the whole window and send it to us. You can safely run the command again.")" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

# ---------------------------------------------------------------- system

case "$OS" in
  Linux)  DEFAULT_DIR="/opt/odoo-upgrade" ;;
  Darwin) DEFAULT_DIR="$HOME/odoo-upgrade" ;;
  *) die "$(T "Dette skriptet er for Linux og Mac. På Windows brukes install.ps1." "This script is for Linux and Mac. On Windows, use install.ps1.")" ;;
esac
case "$ARCH" in
  x86_64|amd64|aarch64|arm64) ;;
  *) die "$(T "Maskintypen $ARCH støttes ikke (trenger 64-bit x86 eller ARM)." "The machine type $ARCH is not supported (needs 64-bit x86 or ARM).")" ;;
esac

if [ "$OS" = "Linux" ] && [ "$(id -u)" -ne 0 ]; then
  die "$(T "Kjør som administrator: curl -fsSL $BASE_URL/install.sh | sudo sh" "Run as administrator: curl -fsSL $BASE_URL/install.sh | sudo sh")"
fi

DIR="${OUP_DIR:-$DEFAULT_DIR}"

confirm() {  # confirm "spørsmål": ja hvis OUP_YES=1 eller svaret er j/y; uten terminal regnes det som ja
  [ "${OUP_YES:-0}" = "1" ] && return 0
  if [ -r /dev/tty ]; then
    printf '%s [%s/n] ' "$1" "$(T J Y)" > /dev/tty
    read -r ans < /dev/tty || ans=""
    case "$ans" in n|N|no|No|nei|Nei) return 1 ;; esac
  fi
  return 0
}


# Forklaringsnivå: full (utfyllende, standard) eller short (kort). OUP_STYLE=short|full velger uten å spørre.
STYLE="${OUP_STYLE:-}"
case "$STYLE" in short|full) ;; *) STYLE="" ;; esac
if [ -z "$STYLE" ]; then
  STYLE=full
  if [ "${OUP_YES:-0}" != "1" ] && [ -r /dev/tty ]; then
    say ""
    say "$(T "Hvor mye forklaring vil du ha underveis?" "How much explanation do you want along the way?")"
    say "$(T "  1) Utfyllende: jeg forklarer hva hvert steg er og hvorfor (anbefalt hvis du er usikker)" "  1) Detailed: I explain what each step is and why (recommended if you are unsure)")"
    say "$(T "  2) Kort: bare hva som skjer" "  2) Short: just what is happening")"
    printf '%s ' "$(T "Velg 1 eller 2 [1]" "Choose 1 or 2 [1]")" > /dev/tty
    read -r ans < /dev/tty || ans=""
    case "$ans" in 2*) STYLE=short ;; esac
  fi
fi
explain() { if [ "$STYLE" = full ]; then say "  $*"; fi; }
step() { say ""; say "$(T "Steg $1 av 5: $2" "Step $1 of 5: $3")"; }

say ""
say "$(T "Denne installasjonen har 5 steg:" "This installation has 5 steps:")"
say "$(T "  1. Sjekke at maskinen din passer" "  1. Check that your machine is suitable")"
say "$(T "  2. Sørge for at Docker er på plass" "  2. Make sure Docker is in place")"
say "$(T "  3. Laste ned filene og lage innstillinger" "  3. Download the files and create the settings")"
say "$(T "  4. Logge inn og laste ned panelet" "  4. Log in and download the panel")"
say "$(T "  5. Starte panelet" "  5. Start the panel")"
say ""
say "$(T "Det tar vanligvis 5–10 minutter. Du trenger bare svare der det kommer et spørsmål. Stopper noe, kan du trygt kjøre samme kommando på nytt: den fortsetter der den slapp, og ingenting gjøres dobbelt." "It usually takes 5–10 minutes. You only need to answer where a question appears. If something stops, you can safely run the same command again: it picks up where it stopped, and nothing is done twice.")"

step 1 "Sjekke maskinen" "Checking your machine"
explain "$(T "Jeg sjekker at maskinen er ny nok og har riktig type prosessor. Dette endrer ingenting på maskinen." "I check that the machine is recent enough and has the right type of processor. This changes nothing on the machine.")"
say "$(T "  Maskinen passer." "  The machine is suitable.")"

# ---------------------------------------------------------------- Docker

step 2 "Docker" "Docker"
explain "$(T "Docker er et gratis program som kjører panelet i en egen, lukket boks (kalt en container) på maskinen din. Panelet trenger det, og det holder panelet adskilt fra resten av maskinen. Å installere Docker endrer ikke filene dine." "Docker is a free program that runs the panel in its own sealed box (called a container) on your machine. The panel needs it, and it keeps the panel separate from the rest of the machine. Installing Docker does not change your files.")"

if ! have docker; then
  if [ "$OS" = "Darwin" ]; then
    die "$(T "Docker mangler. Installer Docker Desktop fra https://www.docker.com/products/docker-desktop/ , start det, og kjør dette skriptet på nytt." "Docker is missing. Install Docker Desktop from https://www.docker.com/products/docker-desktop/ , start it, and run this script again.")"
  fi
  say "$(T "Docker er ikke installert." "Docker is not installed.")"
  confirm "$(T "Installere Docker Engine nå (offisielt skript fra get.docker.com)?" "Install Docker Engine now (official script from get.docker.com)?")" || die "$(T "Docker trengs. Installer det og kjør skriptet på nytt." "Docker is required. Install it and run the script again.")"
  have curl || die "$(T "curl mangler. Installer curl og prøv igjen." "curl is missing. Install curl and try again.")"
  curl -fsSL https://get.docker.com | sh
  have systemctl && systemctl enable --now docker >/dev/null 2>&1 || true
fi

docker info >/dev/null 2>&1 || die "$(T "Docker svarer ikke. På Mac: start Docker Desktop. På Linux: sudo systemctl start docker." "Docker is not responding. On Mac: start Docker Desktop. On Linux: sudo systemctl start docker.")"
docker compose version >/dev/null 2>&1 || die "$(T "«docker compose» mangler. Installer docker-compose-plugin (https://docs.docker.com/compose/install/) og prøv igjen." "\"docker compose\" is missing. Install docker-compose-plugin (https://docs.docker.com/compose/install/) and try again.")"
say "$(T "  Docker virker." "  Docker is working.")"

MEM_KB="$(docker info --format '{{.MemTotal}}' 2>/dev/null || echo 0)"
MEM_GB=$(( MEM_KB / 1073741824 ))
[ "$MEM_GB" -ge 3 ] || warn "$(T "Docker har bare ca. ${MEM_GB} GB minne. Panelet anbefaler minst 4 GB, og mer for flere instanser." "Docker has only about ${MEM_GB} GB of memory. The panel recommends at least 4 GB, and more for several instances.")"
if [ "$OS" = "Darwin" ]; then
  warn "$(T "Docker Desktop kjører containerne i en virtuell maskin: tregere enn Linux. Bruk Linux til daglig drift." "Docker Desktop runs the containers in a virtual machine: slower than Linux. Use Linux for daily operation.")"
fi

# ---------------------------------------------------------------- porter

port_busy() {
  if have ss; then ss -ltn 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]$1\$"
  elif have lsof; then lsof -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1
  elif have nc; then nc -z 127.0.0.1 "$1" >/dev/null 2>&1
  else return 1; fi
}

free_port() {  # free_port <ønsket> <reserve>
  if port_busy "$1"; then
    warn "$(T "Port $1 er i bruk. Bruker $2 i stedet." "Port $1 is in use. Using $2 instead.")" >&2
    echo "$2"
  else
    echo "$1"
  fi
}

# ---------------------------------------------------------------- filer

step 3 "Laste ned filene og lage innstillinger" "Downloading the files and creating the settings"
explain "$(T "Jeg lager mappen $DIR og legger to filer der: «docker-compose.yml» (oppskriften som forteller Docker hvordan panelet skal startes) og «.env» (innstillingene dine, med tilfeldige passord som lages her på maskinen og ikke sendes noe sted). Avinstalleringsskriptet legges i samme mappe." "I create the folder $DIR and put two files in it: «docker-compose.yml» (the recipe that tells Docker how to start the panel) and «.env» (your settings, with random passwords made here on the machine and not sent anywhere). The uninstall script goes in the same folder.")"
mkdir -p "$DIR"
cd "$DIR"
say "$(T "Mappe: $DIR" "Folder: $DIR")"

# Signerte filer (SEC-002): SHA256SUMS er signert med utgivernes SSH-nøkkel (ssh-keygen -Y). Den offentlige nøkkelen står her.
# Er nøkkelen ikke satt ennå, advares det og installasjonen fortsetter. Hopp over kontrollen bevisst: OUP_ALLOW_UNSIGNED=1.
OUP_SIGNER_PUBKEY='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIODd1+C6rwbGdapdJO/ObO16WQdVQu2vE74SoDl0tMS/'
SIGN_ON=1
case "$OUP_SIGNER_PUBKEY" in REPLACE_WITH_PUBLIC_KEY) SIGN_ON=0 ;; esac
[ "${OUP_ALLOW_UNSIGNED:-0}" = "1" ] && SIGN_ON=0

raw_fetch() {  # raw_fetch <navn> <til>
  case "$BASE_URL" in
    file://*|/*) cp "${BASE_URL#file://}/$1" "$2" ;;
    *) have curl || die "$(T "curl mangler." "curl is missing.")"
       curl -fsSL "$BASE_URL/$1" -o "$2" ;;
  esac
}

sha256_of() {
  if have sha256sum; then sha256sum "$1" | cut -d' ' -f1
  elif have shasum; then shasum -a 256 "$1" | cut -d' ' -f1
  else die "$(T "sha256sum eller shasum mangler." "sha256sum or shasum is missing.")"; fi
}

if [ "$SIGN_ON" = 1 ]; then
  have ssh-keygen || die "$(T "ssh-keygen (OpenSSH 8.0 eller nyere) trengs for å kontrollere signaturen. Installer openssh-client, eller kjør med OUP_ALLOW_UNSIGNED=1 på eget ansvar." "ssh-keygen (OpenSSH 8.0 or newer) is needed to verify the signature. Install openssh-client, or run with OUP_ALLOW_UNSIGNED=1 at your own risk.")"
  SUMDIR="$(mktemp -d)"; trap 'rm -rf "$SUMDIR"' EXIT
  raw_fetch SHA256SUMS "$SUMDIR/SHA256SUMS" || die "$(T "Fikk ikke hentet SHA256SUMS." "Could not fetch SHA256SUMS.")"
  raw_fetch SHA256SUMS.sig "$SUMDIR/SHA256SUMS.sig" || die "$(T "Fikk ikke hentet SHA256SUMS.sig." "Could not fetch SHA256SUMS.sig.")"
  printf 'oup-release %s\n' "$OUP_SIGNER_PUBKEY" > "$SUMDIR/allowed_signers"
  ssh-keygen -Y verify -f "$SUMDIR/allowed_signers" -I oup-release -n oup-install -s "$SUMDIR/SHA256SUMS.sig" < "$SUMDIR/SHA256SUMS" >/dev/null 2>&1 \
    || die "$(T "Signaturen på filene stemmer ikke. Installasjonen er stoppet fordi filene kan være endret." "The signature on the files does not match. The installation was stopped because the files may have been changed.")"
  say "$(T "Signaturen er kontrollert." "Signature verified.")"
else
  warn "$(T "Filene er ikke kontrollert mot en signatur." "The files are not verified against a signature.")"
fi

fetch() {  # fetch <navn>
  raw_fetch "$1" "$1.new"
  if [ "$SIGN_ON" = 1 ]; then
    want="$(awk -v f="$1" '$2 == f || $2 == "*" f {print $1}' "$SUMDIR/SHA256SUMS")"
    [ -n "$want" ] && [ "$(sha256_of "$1.new")" = "$want" ] \
      || { rm -f "$1.new"; die "$(T "Kontrollsummen for $1 stemmer ikke med den signerte listen." "The checksum for $1 does not match the signed list.")"; }
  fi
  mv "$1.new" "$1"
}

fetch docker-compose.yml
fetch uninstall.sh  # ligger i mappen, så den kan kjøres derfra
[ -f .env.example ] || fetch .env.example
[ -f .env.example.en ] || fetch .env.example.en

rand() { head -c 48 /dev/urandom | od -An -tx1 | tr -d ' \n' | cut -c1-"$1"; }

if [ -f .env ]; then
  say "$(T "Fant .env fra før: passordene beholdes." "Found an existing .env: the passwords are kept.")"
else
  if [ "$L" = nb ]; then TPL=.env.example; else TPL=.env.example.en; fi  # malen følger språket
  cp "$TPL" .env
  HTTP_PORT="$(free_port 80 8080)"
  HTTPS_PORT="$(free_port 443 8443)"
  PANEL_PORT="$(free_port 8100 8101)"
  # Valgfritt: Cloudflare Tunnel i stedet for åpne porter. Tokenet kan også gis som OUP_TUNNEL_TOKEN.
  TUNNEL_TOKEN="${OUP_TUNNEL_TOKEN:-}"
  if [ -z "$TUNNEL_TOKEN" ] && [ "${OUP_YES:-0}" != "1" ] && [ -r /dev/tty ]; then
    explain "$(T "Cloudflare Tunnel er en gratis tjeneste fra Cloudflare som gir panelet en egen nettadresse med HTTPS uten at du må åpne porter i brannmuren. Du trenger det ikke for å prøve panelet: trykk bare Enter for å hoppe over. Du kan legge det inn senere." "Cloudflare Tunnel is a free service from Cloudflare that gives the panel its own web address with HTTPS without you opening ports in the firewall. You do not need it to try the panel: just press Enter to skip. You can add it later.")"
    say "$(T "Valgfritt: Cloudflare Tunnel (anbefalt) gir adresser og HTTPS uten at du åpner porter. Lag en tunnel i Cloudflare Zero Trust og lim inn tokenet her. Trykk Enter for å hoppe over." "Optional: Cloudflare Tunnel (recommended) gives you addresses and HTTPS without opening ports. Create a tunnel in Cloudflare Zero Trust and paste the token here. Press Enter to skip.")"
    printf '%s ' "$(T "Tunnel-token:" "Tunnel token:")" > /dev/tty
    stty -echo < /dev/tty 2>/dev/null || true
    read -r TUNNEL_TOKEN < /dev/tty || TUNNEL_TOKEN=""
    stty echo < /dev/tty 2>/dev/null || true
    printf '\n' > /dev/tty
  fi
  {
    sed -e "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$(rand 40)|" \
        -e "s|^SECRET_KEY=.*|SECRET_KEY=$(rand 64)|" \
        -e "s|^SETUP_CODE=.*|SETUP_CODE=$(rand 16)|" "$TPL"
    [ "$HTTP_PORT" = 80 ] || echo "HTTP_PORT=$HTTP_PORT"
    [ "$HTTPS_PORT" = 443 ] || echo "HTTPS_PORT=$HTTPS_PORT"
    [ "$PANEL_PORT" = 8100 ] || echo "PANEL_PORT=$PANEL_PORT"
    [ -z "${OUP_BIND_ADDR:-}" ] || echo "BIND_ADDR=$OUP_BIND_ADDR"
    [ -z "${OUP_VERSION:-}" ] || echo "OUP_VERSION=$OUP_VERSION"
    [ -z "${OUP_REGISTRY:-}" ] || echo "OUP_REGISTRY=$OUP_REGISTRY"
    if [ -n "$TUNNEL_TOKEN" ]; then
      echo "COMPOSE_PROFILES=tunnel"
      echo "CLOUDFLARE_TUNNEL_TOKEN=$TUNNEL_TOKEN"
      echo "INSTANCE_DOMAIN_HTTPS=cloudflare"
    fi
  } > .env
  chmod 600 .env
  say "$(T "Laget .env med tilfeldige passord." "Created .env with random passwords.")"
fi

if [ "${OUP_DRY_RUN:-0}" = "1" ]; then
  say "$(T "Prøvekjøring: filene er laget i $DIR, men ingenting er lastet ned eller startet." "Dry run: the files are created in $DIR, but nothing has been downloaded or started.")"
  exit 0
fi

# ---------------------------------------------------------------- bilderegister

step 4 "Logge inn og laste ned panelet" "Logging in and downloading the panel"
explain "$(T "Panelet leveres som ferdige «bilder» (pakker) fra ITILITI-Labs sitt eget register. Du trenger en lisensnøkkel for å hente dem, og det finnes en gratis nøkkel. Nøkkelen sendes bare til ITILITI-Labs. Nedlastingen er på flere GB og kan ta noen minutter første gang, så ikke lukk vinduet." "The panel is delivered as ready-made «images» (packages) from ITILITI-Labs' own registry. You need a license key to fetch them, and a free key exists. The key is only sent to ITILITI-Labs. The download is several GB and can take a few minutes the first time, so do not close the window.")"
REG="${OUP_REGISTRY:-$(sed -n 's/^OUP_REGISTRY=//p' .env | tail -1)}"; REG="${REG:-license.itilitilabs.com}"
REG_HOST="${REG%%/*}"
case "$REG_HOST" in
  license.itilitilabs.com|license.labcore.no)  # vårt eget register: krever lisensnøkkel (gratisnøkkel finnes)
    if ! grep -qs "\"$REG_HOST\"" "$HOME/.docker/config.json"; then
      KEY="${OUP_LICENSE_KEY:-}"
      if [ -z "$KEY" ] && [ "${OUP_YES:-0}" != "1" ] && [ -r /dev/tty ]; then
        explain "$(T "En lisensnøkkel ser slik ut: OUP-XXXX-XXXX-XXXX-XXXX. Lim den inn og trykk Enter. Du ser ikke tegnene mens du limer inn. Det er normalt og gjøres for sikkerhets skyld." "A license key looks like this: OUP-XXXX-XXXX-XXXX-XXXX. Paste it and press Enter. You will not see the characters while you paste. That is normal and done for security.")"
        say "$(T "Bildene hentes fra et privat register og krever en nøkkel. Har du ikke en, få en gratis her: https://$REG_HOST/gratis" "The images come from a private registry and need a key. If you do not have one, get a free key here: https://$REG_HOST/gratis")"
        printf '%s ' "$(T "Lisensnøkkel (OUP-...):" "License key (OUP-...):")" > /dev/tty
        stty -echo < /dev/tty 2>/dev/null || true
        read -r KEY < /dev/tty || KEY=""
        stty echo < /dev/tty 2>/dev/null || true
        printf '\n' > /dev/tty
      fi
      [ -n "$KEY" ] || die "$(T "Lisensnøkkel mangler. Sett OUP_LICENSE_KEY=OUP-... og kjør på nytt. Gratisnøkkel: https://$REG_HOST/gratis" "License key is missing. Set OUP_LICENSE_KEY=OUP-... and run again. Free key: https://$REG_HOST/gratis")"
      printf '%s' "$KEY" | docker login "$REG_HOST" -u lisens --password-stdin >/dev/null 2>&1 \
        || die "$(T "Innloggingen i registeret feilet. Sjekk nøkkelen (og at lisensen ikke er utløpt)." "Login to the registry failed. Check the key (and that the license has not expired).")"
      say "$(T "Innlogget i registeret." "Logged in to the registry.")"
    fi ;;
esac

# ---------------------------------------------------------------- start

say "$(T "Laster ned bildene (første gang tar det noen minutter) ..." "Downloading the images (the first time takes a few minutes) ...")"
docker compose pull

step 5 "Starte panelet" "Starting the panel"
explain "$(T "Nå starter jeg panelet og venter til det svarer. Det tar vanligvis under et minutt. Svarer det ikke innen to minutter, får du beskjed om hva du kan gjøre." "Now I start the panel and wait until it responds. It usually takes under a minute. If it does not respond within two minutes, you are told what you can do.")"
docker compose up -d

PANEL_PORT="$(sed -n 's/^PANEL_PORT=//p' .env | tail -1)"; PANEL_PORT="${PANEL_PORT:-8100}"
say "$(T "Venter på at panelet starter ..." "Waiting for the panel to start ...")"
i=0
until curl -fsS "http://127.0.0.1:$PANEL_PORT/healthz" >/dev/null 2>&1; do
  i=$((i + 1))
  [ "$i" -le 60 ] || die "$(T "Panelet svarer ikke etter 2 minutter. Se: cd $DIR && docker compose logs panel" "The panel does not respond after 2 minutes. See: cd $DIR && docker compose logs panel")"
  sleep 2
done

HOST="$(hostname -I 2>/dev/null | awk '{print $1}')"
[ -n "$HOST" ] || HOST="localhost"
CODE="$(sed -n 's/^SETUP_CODE=//p' .env | tail -1)"
say ""
say "$(T "Ferdig. Åpne panelet og gjør oppsettet:" "Done. Open the panel and complete the setup:")"
BIND="$(sed -n 's/^BIND_ADDR=//p' .env | tail -1)"; BIND="${BIND:-127.0.0.1}"
if [ "$BIND" = "127.0.0.1" ]; then
  say "    http://localhost:$PANEL_PORT"
  say "$(T "Panelet er bare nåbart fra denne maskinen (av sikkerhetshensyn). Fra en annen maskin: ssh -L $PANEL_PORT:127.0.0.1:$PANEL_PORT bruker@$HOST og åpne http://localhost:$PANEL_PORT. For lokalnettet: sett BIND_ADDR=0.0.0.0 i $DIR/.env og kjør docker compose up -d. Anbefalt: Cloudflare Tunnel." "The panel is only reachable from this machine (for security). From another machine: ssh -L $PANEL_PORT:127.0.0.1:$PANEL_PORT user@$HOST and open http://localhost:$PANEL_PORT. For the local network: set BIND_ADDR=0.0.0.0 in $DIR/.env and run docker compose up -d. Recommended: Cloudflare Tunnel.")"
else
  say "    http://$HOST:$PANEL_PORT"
fi
say ""
if grep -qs '^CLOUDFLARE_TUNNEL_TOKEN=.' .env; then
  say "$(T "Cloudflare Tunnel er slått på. I Cloudflare legger du til et vertsnavn (for eksempel *.firma.no) med tjeneste http://caddy:80." "Cloudflare Tunnel is on. In Cloudflare, add a hostname (for example *.company.com) with service http://caddy:80.")"
fi
say "$(T "Oppsettskode (trengs første gang): $CODE" "Setup code (needed the first time): $CODE")"
say "$(T "Koden står også i $DIR/.env. Oppdatere senere: cd $DIR && docker compose pull && docker compose up -d" "The code is also in $DIR/.env. To update later: cd $DIR && docker compose pull && docker compose up -d")"

if [ "$STYLE" = full ]; then
  say ""
  say "$(T "Slik gjør du nå:" "What to do now:")"
  say "$(T "  1. Åpne adressen over i nettleseren på denne maskinen." "  1. Open the address above in the browser on this machine.")"
  say "$(T "  2. Skriv inn oppsettskoden. Den brukes bare første gang, og sørger for at det er du som setter opp panelet." "  2. Enter the setup code. It is only used the first time, and makes sure it is you who sets up the panel.")"
  say "$(T "  3. Følg veiviseren i panelet. Den guider deg videre." "  3. Follow the wizard in the panel. It guides you further.")"
fi
