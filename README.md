# ITILITI Upgrade Panel for Odoo: installation

**English** | [Norsk](#norsk)

## ITILITI Upgrade Panel for Odoo: installation

The panel tests and runs Odoo upgrades with OCA OpenUpgrade, without a command line. This repository contains only what you need to install it. The application itself is pulled as ready-made Docker images.

### Install

**Linux** (recommended for production). Installs Docker if it is missing:

```bash
curl -fsSL https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main/install.sh | sudo sh
```

**Windows 10/11** (Docker Desktop with WSL2), in PowerShell:

```powershell
irm https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main/install.ps1 | iex
```

**Mac** (Docker Desktop must be installed and running):

```bash
curl -fsSL https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main/install.sh | sh
```

The images come from a private registry. The script asks for a **license key** (`OUP-...`) and logs in with it. You can get a free key (1 customer, 1 instance, 1 staging, 1 job) at https://itilitilabs.com: press **Get started** and enter your e-mail. For unattended installs, set `OUP_LICENSE_KEY=OUP-...`.

The script creates a folder (`/opt/odoo-upgrade` on Linux, `odoo-upgrade` in your home folder otherwise), generates random passwords in `.env`, downloads the images and starts everything. At the end it prints the address of the panel and a **setup code**. Open the address, enter the code and follow the setup wizard.

Run the same command again to update the installation files. `.env` and the passwords are kept.

The installer works in numbered steps ("Step 2 of 5"). At the start it asks how much explanation you want: **detailed** (explains each step and the words used, for beginners) or **short**. Set `OUP_STYLE=full` or `OUP_STYLE=short` to choose without being asked. The uninstall script has the same choice.

> The installer messages are currently in Norwegian. The panel itself is being translated.

### Requirements

* 4 GB RAM or more (more with more instances), 20 GB disk or more.
* 64-bit x86 or ARM.
* Ports 80 and 443 open if you use your own domain (for HTTPS). If they are taken, the script picks other ports and tells you. Or use Cloudflare Tunnel (below) and keep every port closed.
* **Windows and Mac** run the containers in a virtual machine, which is slower and uses more memory. Use Linux for production.
* **Docker Desktop** is free for companies with fewer than 250 employees and less than USD 10 million in revenue. Docker Engine on Linux has no such requirement.

#### Windows: first-time notes

* **Docker account:** not needed. Skip the sign-in if Docker Desktop asks for it. You only accept the license terms.
* **WSL2:** Docker Desktop runs the containers in WSL2. If it is not turned on, the install script explains what it is and offers to run `wsl --install --no-distribution` for you (this needs PowerShell as administrator, and a restart afterwards). You can also run that command yourself.
* If virtualization is off in the BIOS (VT-x or AMD-V), turn it on there. Newer machines usually have it on.

### Cloudflare Tunnel (optional, recommended)

With a tunnel you don't open any ports. The server connects out to Cloudflare. You need a Cloudflare account and a domain there.

1. In Cloudflare Zero Trust, go to Networks → Tunnels, create a tunnel and copy its token.
2. Add a public hostname, for example `*.company.com`, with service `http://caddy:80`.
3. In `.env`, set `COMPOSE_PROFILES=tunnel`, `CLOUDFLARE_TUNNEL_TOKEN=<token>` and `INSTANCE_DOMAIN_HTTPS=cloudflare`.
4. The installer also asks for the tunnel token (or set `OUP_TUNNEL_TOKEN`) and fills in step 3 for you. If you add it later, run `docker compose up -d`. Then open Settings → Domains in the panel and press "Check the domain".

### Operation

```bash
cd /opt/odoo-upgrade
docker compose ps                             # status
docker compose logs -f panel                  # logs
docker compose pull && docker compose up -d   # update
```

Data lives in the Docker volumes `pgdata` and `oup-data`. Back up both. Set `OUP_DATA` in `.env` to a folder (for example `/srv/oup`) if you want the files in a regular folder.

### Uninstall

By default the uninstall script stops and removes the containers and images but **keeps all your data** (databases, backups, certificates). Add `--purge` to delete everything, including the folder with `.env`. Purge cannot be undone and asks you to type `SLETT` to confirm. Take a backup first.

The installer puts the uninstall script in the install folder, so run it from there.

* Linux and Mac: `sudo sh uninstall.sh` (or `sudo sh uninstall.sh --purge`)
* Windows (PowerShell): `powershell -ExecutionPolicy Bypass -File .\uninstall.ps1` (or add `-Purge` at the end)

On Windows, plain `.\uninstall.ps1` often fails with "running scripts is disabled on this system". That is Windows blocking local scripts, not a fault in the script. The command above turns the block off for that one run only and changes no settings. Without a local file you can also run `irm https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main/uninstall.ps1 | iex` (keeps your data); to delete everything that way, run `$env:OUP_PURGE='1'` first.

Before removing anything, the script offers (recommended, Enter means yes) to release the license key, so you can activate it on another machine. This needs the panel to be running. If it is not, use "Use the key here" in the new panel.

It only touches what belongs to the panel: the `odoo-upgrade` compose project and the instances the panel created. Other containers are left alone. Afterwards, remove the tunnel and DNS records in Cloudflare yourself if you used them, and cancel the license if it is paid. Docker itself is not removed by default. On Windows the script then asks, separately and with "no" as the default, whether to remove Docker Desktop and WSL too. It leaves WSL alone if other Linux installations use it.

### Other files

* `docker-compose.yml`: the whole setup (panel, PostgreSQL, OpenUpgrade workers and Caddy for HTTPS).
* `.env.example`: all options. The installer creates `.env` from it.

The agent installed in the customer's Odoo is in [odoo-upgrade-agent](https://github.com/itilitias/odoo-upgrade-agent). Open-source components and their licenses: see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

---

# Norsk

## ITILITI Upgrade Panel for Odoo: installasjon

Panelet tester og kjører Odoo-oppgraderinger med OCA OpenUpgrade, uten kommandolinje. Dette repoet har bare det du trenger for å installere det. Selve programmet hentes som ferdige Docker-bilder.

### Installer

**Linux** (anbefalt til daglig drift). Installerer Docker hvis det mangler:

```bash
curl -fsSL https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main/install.sh | sudo sh
```

**Windows 10/11** (Docker Desktop med WSL2), i PowerShell:

```powershell
irm https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main/install.ps1 | iex
```

**Mac** (Docker Desktop må være installert og startet):

```bash
curl -fsSL https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main/install.sh | sh
```

Bildene hentes fra et privat register. Skriptet spør om en **lisensnøkkel** (`OUP-...`) og logger inn med den. Du får en gratis nøkkel (1 kunde, 1 instans, 1 staging, 1 jobb) på https://itilitilabs.com: trykk **Kom i gang** og skriv inn e-posten din. Til uovervåkede installasjoner setter du `OUP_LICENSE_KEY=OUP-...`.

Skriptet lager en mappe (`/opt/odoo-upgrade` på Linux, `odoo-upgrade` i hjemmemappen ellers), genererer tilfeldige passord i `.env`, laster ned bildene og starter alt. Til slutt skriver det ut adressen til panelet og en **oppsettskode**. Åpne adressen, skriv inn koden, og følg oppsettveiviseren.

Kjør samme kommando på nytt for å oppdatere installasjonsfilene. `.env` og passordene beholdes.

Installasjonen går i nummererte steg («Steg 2 av 5»). Først spør den hvor mye forklaring du vil ha: **utfyllende** (forklarer hvert steg og ordene som brukes, for nybegynnere) eller **kort**. Sett `OUP_STYLE=full` eller `OUP_STYLE=short` for å velge uten å bli spurt. Avinstalleringsskriptet har samme valg.

### Krav

* 4 GB minne eller mer (mer jo flere instanser du kjører), 20 GB disk eller mer.
* 64-bit x86 eller ARM.
* Port 80 og 443 åpne hvis du bruker eget domene (for HTTPS). Er de opptatt, velger skriptet andre porter og sier fra. Eller bruk Cloudflare Tunnel (under) og la alle porter stå lukket.
* **Windows og Mac** kjører containerne i en virtuell maskin, som er tregere og bruker mer minne. Bruk Linux til drift.
* **Docker Desktop** er gratis for virksomheter med under 250 ansatte og under 10 millioner dollar i omsetning. Docker Engine på Linux har ikke det kravet.

#### Windows: første gang

* **Konto hos Docker:** trengs ikke. Hopp over innlogging hvis Docker Desktop ber om det. Du må bare godta lisensvilkårene.
* **WSL2:** Docker Desktop kjører containerne i WSL2. Er det ikke slått på, forklarer installasjonsskriptet hva det er og tilbyr å kjøre `wsl --install --no-distribution` for deg (det krever PowerShell som administrator, og omstart etterpå). Du kan også kjøre kommandoen selv.
* Er virtualisering slått av i BIOS (VT-x eller AMD-V), må du slå det på der. Nyere maskiner har det vanligvis på.

### Cloudflare Tunnel (valgfritt, anbefalt)

Med en tunnel åpner du ingen porter. Serveren kobler seg ut til Cloudflare. Du trenger en Cloudflare-konto og et domene der.

1. I Cloudflare Zero Trust går du til Networks → Tunnels, lager en tunnel og kopierer tokenet.
2. Legg til et offentlig vertsnavn, for eksempel `*.firma.no`, med tjeneste `http://caddy:80`.
3. I `.env` setter du `COMPOSE_PROFILES=tunnel`, `CLOUDFLARE_TUNNEL_TOKEN=<token>` og `INSTANCE_DOMAIN_HTTPS=cloudflare`.
4. Installasjonsskriptet spør også etter tunnel-tokenet (eller sett `OUP_TUNNEL_TOKEN`) og fyller inn steg 3 for deg. Legger du det til senere, kjør `docker compose up -d`. Åpne så Innstillinger → Domener i panelet og trykk «Sjekk domenet».

### Drift

```bash
cd /opt/odoo-upgrade
docker compose ps                         # status
docker compose logs -f panel              # logg
docker compose pull && docker compose up -d   # oppdater
```

Dataene ligger i Docker-volumene `pgdata` og `oup-data`. Ta backup av begge. Sett `OUP_DATA` i `.env` til en mappe (for eksempel `/srv/oup`) hvis du vil ha filene i en vanlig mappe.

### Avinstaller

Som standard stopper og fjerner avinstalleringsskriptet containerne og bildene, men **beholder alle dataene dine** (databaser, backuper, sertifikater). Legg til `--purge` for å slette alt, også mappen med `.env`. Purge kan ikke angres og ber deg skrive `SLETT` for å bekrefte. Ta backup først.

Installasjonen legger avinstalleringsskriptet i installasjonsmappen, så kjør det derfra.

* Linux og Mac: `sudo sh uninstall.sh` (eller `sudo sh uninstall.sh --purge`)
* Windows (PowerShell): `powershell -ExecutionPolicy Bypass -File .\uninstall.ps1` (eller legg til `-Purge` på slutten)

På Windows feiler ofte bare `.\uninstall.ps1` med «running scripts is disabled on this system». Det er Windows som blokkerer lokale skript, ikke en feil i skriptet. Kommandoen over slår sperren av bare for den ene kjøringen og endrer ingen innstillinger. Uten lokal fil kan du også kjøre `irm https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main/uninstall.ps1 | iex` (beholder dataene dine); for å slette alt på den måten, kjør `$env:OUP_PURGE='1'` først.

Før noe fjernes, tilbyr skriptet (anbefalt, Enter betyr ja) å frigjøre lisensnøkkelen, så du kan aktivere den på en annen maskin. Det krever at panelet kjører. Gjør det ikke det, bruk «Bruk nøkkelen her» i det nye panelet.

Det rører bare det som hører til panelet: compose-prosjektet `odoo-upgrade` og instansene panelet har laget. Andre containere blir stående. Etterpå fjerner du selv tunnelen og DNS-postene i Cloudflare hvis du brukte dem, og sier opp lisensen hvis den er betalt. Docker selv fjernes ikke som standard. På Windows spør skriptet til slutt, hver for seg og med «nei» som standard, om Docker Desktop og WSL også skal fjernes. Det lar WSL stå hvis andre Linux-installasjoner bruker det.

### Andre filer

* `docker-compose.yml`: hele oppsettet (panel, PostgreSQL, OpenUpgrade-workere og Caddy som ordner HTTPS).
* `.env.example`: alle valg. Installasjonen lager `.env` av den.

Agenten som installeres i kundens Odoo ligger i [odoo-upgrade-agent](https://github.com/itilitias/odoo-upgrade-agent). Åpen kildekode-komponenter og lisensene deres: se [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Signerte filer (SEC-002)

Installasjonsfilene er sjekket mot `SHA256SUMS`, som utgiveren signerer med en SSH-nøkkel (`ssh-keygen -Y sign`). Installerne kontrollerer signaturen mot den offentlige nøkkelen som står i `install.sh` og `install.ps1`, og stopper hvis noe ikke stemmer. Krever `ssh-keygen` (OpenSSH 8.0+; på Windows funksjonen «OpenSSH-klient»). Hopp over bare bevisst: `OUP_ALLOW_UNSIGNED=1`.

Utgiver: se `tools/sign-release.sh`. Nøkkelen lages én gang med `ssh-keygen -t ed25519 -f oup-release-key -C oup-release`; hver endring i de listede filene må signeres på nytt før den committes.

Signeringen er av til den offentlige nøkkelen er satt (da advarer installerne om at filene ikke er kontrollert).
