<#
.SYNOPSIS
  Fjerner ITILITI Upgrade Panel for Odoo på Windows. / Removes the panel on Windows.

.DESCRIPTION
  Standard: stopper og fjerner containere og bilder, men BEHOLDER alle data (databaser, backuper, sertifikater).
  -Purge:   sletter også alle data og mappen med .env. Kan ikke angres. Ta backup først.

    .\uninstall.ps1
    .\uninstall.ps1 -Purge

  Sier Windows «running scripts is disabled on this system», kjør i stedet:
    powershell -ExecutionPolicy Bypass -File .\uninstall.ps1 [-Purge]
  Uten lokal fil: irm https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main/uninstall.ps1 | iex
  (da slettes alt bare hvis du først setter `$env:OUP_PURGE='1'`).

  OUP_STYLE=full|short velger utfyllende eller korte forklaringer (ellers spørres du).
  Valg (miljøvariabler): OUP_DIR (mappen panelet ligger i), OUP_YES=1 (ikke spør; -Purge krever likevel at du skriver SLETT),
  OUP_CONFIRM=SLETT (bekreftelse for -Purge uten terminal), OUP_LANG=nb eller en (språk på meldingene), OUP_PURGE=1 (samme som -Purge når skriptet kjøres med irm | iex).
#>
param([switch]$Purge)
if ($env:OUP_PURGE -eq '1') { $Purge = [switch]$true }
$ErrorActionPreference = 'Stop'

# Windows PowerShell 5.1 gjør stderr fra .exe-filer til en avsluttende feil når $ErrorActionPreference er 'Stop'.
function Test-Native([string]$Exe, [string[]]$Arguments) {
  $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { & $Exe @Arguments *> $null; return ($LASTEXITCODE -eq 0) } catch { return $false } finally { $ErrorActionPreference = $old }
}

$Dir = if ($env:OUP_DIR) { $env:OUP_DIR } else { Join-Path $env:USERPROFILE 'odoo-upgrade' }
$Yes = $env:OUP_YES -eq '1'
$Lang = if ($env:OUP_LANG) { $env:OUP_LANG } else { (Get-UICulture).Name }
$Nb = $Lang -match '^(nb|nn|no)'
function T($no, $en) { if ($Nb) { $no } else { $en } }
function Say($t) { Write-Host $t }
function Die($t) { Write-Host "$(T 'FEIL' 'ERROR'): $t" -ForegroundColor Red; Write-Host (T "Kom du ikke videre? Ta et skjermbilde av hele vinduet og send det til oss. Ingenting er slettet med mindre skriptet sa at det var ferdig." "Stuck? Take a screenshot of the whole window and send it to us. Nothing is deleted unless the script said it was done."); throw $t }
function Lines($cmdOutput) { @($cmdOutput | Where-Object { $_ -and "$_".Trim() }) }

$Style = if ($env:OUP_STYLE -in @('short','full')) { $env:OUP_STYLE } else { '' }
if (-not $Style) {
  $Style = 'full'
  if (-not $Yes -and [Environment]::UserInteractive) {
    Say ''
    Say (T "Hvor mye forklaring vil du ha underveis?" "How much explanation do you want along the way?")
    Say (T "  1) Utfyllende: jeg forklarer hva hvert steg er og hvorfor (anbefalt hvis du er usikker)" "  1) Detailed: I explain what each step is and why (recommended if you are unsure)")
    Say (T "  2) Kort: bare hva som skjer" "  2) Short: just what is happening")
    $ans = Read-Host (T "Velg 1 eller 2 [1]" "Choose 1 or 2 [1]")
    if ($ans -match '^\s*2') { $Style = 'short' }
  }
}
$Full = ($Style -eq 'full')
function Explain($t) { if ($Full) { Say ('  ' + $t) } }
function Step($n, $no, $en) { Say ''; Say (T "Steg $n av 4: $no" "Step $n of 4: $en") }

Say ''
Say (T "Denne avinstallasjonen har 4 steg:" "This uninstall has 4 steps:")
Say (T "  1. Se hva som finnes" "  1. See what is there")
Say (T "  2. Bekrefte hva som fjernes" "  2. Confirm what will be removed")
Say (T "  3. Frigjøre lisensnøkkelen og fjerne panelet" "  3. Release the license key and remove the panel")
Say (T "  4. Valgfritt: fjerne Docker og WSL" "  4. Optional: remove Docker and WSL")
Say ''
Say (T "Du blir spurt før noe fjernes. Standard fjerner programmene, men beholder dataene dine." "You are asked before anything is removed. By default the programs are removed, but your data is kept.")

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { Die (T 'Docker finnes ikke på denne maskinen, så det er ingenting å fjerne her.' 'Docker is not installed on this machine, so there is nothing to remove here.') }
if (-not (Test-Native 'docker' @('info'))) { Die (T 'Docker svarer ikke. Start Docker Desktop og prøv igjen.' 'Docker is not responding. Start Docker Desktop and try again.') }

# ---------------------------------------------------------------- hva finnes
Step 1 'Se hva som finnes' 'See what is there'
Explain (T "Jeg ser bare på det som hører til panelet: containere (programmene som kjører), bilder (nedlastede pakker) og volumer (der dataene dine ligger). Andre programmer i Docker røres ikke." "I only look at what belongs to the panel: containers (the programs that run), images (downloaded packages) and volumes (where your data lives). Other programs in Docker are not touched.")
# Bare det som tilhører panelet: compose-prosjektet «odoo-upgrade» og alt panelet har merket med oup.instance
$projConts = Lines (docker ps -a --filter 'label=com.docker.compose.project=odoo-upgrade' --format '{{.Names}}')
$instConts = Lines (docker ps -a --filter 'label=oup.instance' --format '{{.Names}}')
$images    = Lines (docker images --filter 'reference=oup-odoo' --format '{{.Repository}}:{{.Tag}}')
$instVols  = Lines (docker volume ls --filter 'label=oup.instance' --format '{{.Name}}')
$projVols  = Lines (docker volume ls --filter 'label=com.docker.compose.project=odoo-upgrade' --format '{{.Name}}')
$haveCompose = Test-Path (Join-Path $Dir 'docker-compose.yml')

if (-not $projConts -and -not $instConts -and -not $instVols -and -not $projVols -and -not (Test-Path $Dir)) {
  Say (T "Fant ikke noe panel her ($Dir). Ingenting å gjøre." "Found no panel here ($Dir). Nothing to do.")
  return
}

Step 2 'Bekrefte hva som fjernes' 'Confirm what will be removed'
Explain (T "Her ser du hva som blir fjernet, og du må bekrefte. Standard beholder dataene dine (databaser, backuper, sertifikater), så du kan installere på nytt og fortsette der du slapp. -Purge sletter også dataene, og det kan ikke angres." "Here you see what will be removed, and you must confirm. By default your data is kept (databases, backups, certificates), so you can reinstall and continue where you left off. -Purge also deletes the data, and that cannot be undone.")
Say (T 'Dette fjernes:' 'This will be removed:')
Say ("  - " + (T "$($projConts.Count) containere fra panelpakken (panel, database, Caddy, workere, tunnel)" "$($projConts.Count) containers from the panel package (panel, database, Caddy, workers, tunnel)"))
Say ("  - " + (T "$($instConts.Count) instans-containere som panelet har laget" "$($instConts.Count) instance containers created by the panel"))
Say ("  - " + (T "$($images.Count) Odoo-bilder som panelet har bygget, og bildene til panelpakken" "$($images.Count) Odoo images built by the panel, and the panel package images"))
$nVol = $projVols.Count + $instVols.Count
if ($Purge) {
  Say ("  - " + (T "ALLE DATA: $nVol volumer (databaser, backuper, filer, sertifikater)" "ALL DATA: $nVol volumes (databases, backups, files, certificates)"))
  Say ("  - " + (T "Mappen $Dir (inkludert .env)" "The folder $Dir (including .env)"))
  Say ''
  Say (T 'Dette kan ikke angres. Har du tatt backup av det du vil beholde?' 'This cannot be undone. Have you backed up what you want to keep?')
  $confirm = $env:OUP_CONFIRM
  if (-not $confirm -and [Environment]::UserInteractive) { $confirm = Read-Host (T 'Skriv SLETT for å bekrefte' 'Type SLETT to confirm') }
  if ($confirm -ne 'SLETT') { Die (T 'Ikke bekreftet. Ingenting er slettet.' 'Not confirmed. Nothing was deleted.') }
} else {
  Say ("  - " + (T "Dataene beholdes ($nVol volumer). Kjør med -Purge for å slette dem også." "The data is kept ($nVol volumes). Run with -Purge to delete it too."))
  if (-not $Yes) {
    $a = Read-Host "$(T 'Fortsette?' 'Continue?') [$(T 'J' 'Y')/n]"
    if ($a -notmatch '^(|j|y|ja|yes)$') { Die (T 'Avbrutt. Ingenting er endret.' 'Cancelled. Nothing was changed.') }
  }
}

# ---------------------------------------------------------------- lisensnøkkelen
Step 3 'Frigjøre lisensnøkkelen og fjerne panelet' 'Releasing the license key and removing the panel'
Explain (T "Hvis panelet kjører, kan jeg først frigjøre lisensnøkkelen din, slik at du kan bruke den på en annen maskin. Deretter stopper og fjerner jeg panelet." "If the panel is running, I can first release your license key, so you can use it on another machine. Then I stop and remove the panel.")
function Ask-Yes($q) {
  if ($Yes) { return $true }
  if (-not [Environment]::UserInteractive) { return $false }
  $a = Read-Host "$q [$(T 'J' 'Y')/n]"
  return -not ($a -match '^(n|no|nei)$')
}
function Release-License {
  # Bruker panelets egen funksjon, så det virker uansett hvor nøkkelen er lagret
  $oldEap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { $panelId = & docker ps --filter 'label=com.docker.compose.project=odoo-upgrade' --filter 'label=com.docker.compose.service=panel' -q 2>$null | Select-Object -First 1 } catch { $panelId = $null } finally { $ErrorActionPreference = $oldEap }
  if (-not $panelId) {
    Say ('  ' + (T 'Panelet kjører ikke, så nøkkelen ble ikke frigjort. Bruk «Bruk nøkkelen her» i det nye panelet.' 'The panel is not running, so the key was not released. Use "Use the key here" in the new panel.'))
    return
  }
  $code = "from app import license as l; print(l.release() or 'OK')"
  $oldEap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { $out = (& docker exec $panelId python -c $code 2>&1 | Select-Object -Last 1) } catch { $out = "$_" } finally { $ErrorActionPreference = $oldEap }
  if ($out -eq 'OK') { Say ('  ' + (T 'Lisensnøkkelen er frigjort.' 'The license key has been released.')) }
  elseif ("$out" -like 'Ingen nøkkel*') { Say ('  ' + (T 'Det var ikke lagt inn noen lisensnøkkel.' 'No license key had been entered.')) }
  else { Say ('  ' + (T "Kunne ikke frigjøre nøkkelen ($out). Bruk «Bruk nøkkelen her» i det nye panelet." "Could not release the key ($out). Use `"Use the key here`" in the new panel.")) }
}
if ($projConts) {
  Say ''
  if (Ask-Yes (T 'Frigjøre lisensnøkkelen først? Da kan du aktivere den på en annen maskin (anbefalt).' 'Release the license key first? Then you can activate it on another machine (recommended).')) { Release-License }
  else { Say ('  ' + (T 'Hoppet over. Er nøkkelen ikke frigjort, bruk «Bruk nøkkelen her» i det nye panelet.' 'Skipped. If the key is not released, use "Use the key here" in the new panel.')) }
}

# ---------------------------------------------------------------- fjern
# Docker skriver fremdrift til stderr; det skal ikke stoppe opprydningen
$ErrorActionPreference = 'Continue'
if ($instConts) {
  Say (T 'Fjerner instanser ...' 'Removing instances ...')
  & docker rm -f @instConts *> $null
}
if ($haveCompose) {
  Say (T 'Stopper og fjerner panelpakken ...' 'Stopping and removing the panel package ...')
  $env:COMPOSE_PROFILES = '*'
  $args2 = @('compose', '--project-directory', $Dir, '-p', 'odoo-upgrade', 'down', '--remove-orphans', '--rmi', 'all')
  if ($Purge) { $args2 += '--volumes' }
  & docker @args2 2>&1 | ForEach-Object { "  $_" }
} elseif ($projConts) {
  & docker rm -f @projConts *> $null
}
# Hjelpecontaineren fra oppdatering i panelet (kortlevd, men blir liggende)
& docker rm -f oup-updater *> $null
if ($images) {
  $rmi = & docker rmi -f @images 2>&1
  if ($LASTEXITCODE -ne 0) { Say (T '  Kunne ikke fjerne Odoo-bildet:' '  Could not remove the Odoo image:'); $rmi | ForEach-Object { "    $_" } }
}
if ($Purge) {
  Say (T 'Sletter data ...' 'Deleting data ...')
  if ($instVols) { & docker volume rm -f @instVols *> $null }
  if ($projVols) { & docker volume rm -f @projVols *> $null }
  # Mappen slettes bare hvis den ser ut som panelets mappe
  if ((Test-Path (Join-Path $Dir 'docker-compose.yml')) -and (Test-Path (Join-Path $Dir '.env.example'))) {
    Set-Location $env:USERPROFILE
    Remove-Item -Recurse -Force $Dir
  }
}

# ---------------------------------------------------------------- valgfritt: Docker Desktop og WSL
# Dette kan brukes av andre programmer på maskinen, så det spørres alltid, svaret er nei som standard,
# og det gjøres aldri med OUP_YES=1.
function Get-WslDistros {
  try {
    $oldEnc = [Console]::OutputEncoding
    [Console]::OutputEncoding = [System.Text.Encoding]::Unicode
    $l = & wsl.exe -l -q 2>$null
    [Console]::OutputEncoding = $oldEnc
    return @($l | ForEach-Object { ("$_" -replace "`0", '').Trim() } | Where-Object { $_ -and $_ -notmatch '^docker-desktop' })
  } catch { return @() }
}
function Ask-No($q) {
  if ($Yes -or -not [Environment]::UserInteractive) { return $false }
  $a = Read-Host "$q [$(T 'j' 'y')/N]"
  return ($a -match '^(j|y|ja|yes)$')
}

Step 4 'Valgfritt: fjerne Docker og WSL' 'Optional: removing Docker and WSL'
Explain (T "Docker Desktop og WSL kan brukes av andre programmer på maskinen. Jeg lar dem stå med mindre du svarer ja. Trykker du bare Enter, svarer du nei." "Docker Desktop and WSL may be used by other programs on the machine. I leave them in place unless you answer yes. If you just press Enter, you answer no.")
$dockerRemoved = $false
if (Get-Command docker -ErrorAction SilentlyContinue) {
  Say ''
  Say (T 'Docker Desktop er fortsatt installert. Det fjernes ikke av avinstalleringen over, og brukes kanskje av andre programmer.' 'Docker Desktop is still installed. The uninstall above did not remove it, and other programs may use it.')
  if (Ask-No (T 'Fjerne Docker Desktop også? Da slutter Docker å virke for ALLE programmer på maskinen.' 'Remove Docker Desktop too? Then Docker stops working for ALL programs on this machine.')) {
    if (Get-Command winget -ErrorAction SilentlyContinue) {
      & winget uninstall -e --id Docker.DockerDesktop | Out-Host
      $dockerRemoved = $true
    } else {
      Say (T 'Fant ikke winget. Fjern Docker Desktop selv under Innstillinger -> Apper.' 'Could not find winget. Remove Docker Desktop yourself under Settings -> Apps.')
    }
  }
}
if (Get-Command wsl.exe -ErrorAction SilentlyContinue) {
  $others = Get-WslDistros
  if ($others.Count -gt 0) {
    Say ''
    Say ((T 'WSL har andre Linux-installasjoner som ikke hører til panelet: ' 'WSL has other Linux installations that do not belong to the panel: ') + ($others -join ', '))
    Say (T 'Derfor lar vi WSL stå.' 'So we leave WSL in place.')
  } elseif (Ask-No (T 'Fjerne WSL også? Det slutter å virke for alle programmer som bruker det. Funksjonene i Windows (Virtual Machine Platform) står igjen, og er uskadelige.' 'Remove WSL too? It stops working for all programs that use it. The Windows features (Virtual Machine Platform) remain, and are harmless.')) {
    & wsl.exe --uninstall | Out-Host
    Say (T 'WSL er fjernet. Start gjerne maskinen på nytt.' 'WSL is removed. Restart the machine if you like.')
  }
}

Say ''
Say (T 'Ferdig.' 'Done.')
if (-not $Purge) { Say (T "Dataene er beholdt. Installerer du på nytt i $Dir, tas de i bruk igjen." "The data is kept. If you reinstall in $Dir, it is picked up again.") }
Say (T 'Dette gjør du selv, om du brukte det:' 'Do these yourself, if you used them:')
Say ("  - " + (T 'Fjern tunnelen og vertsnavnet i Cloudflare Zero Trust (Networks -> Tunnels).' 'Remove the tunnel and hostname in Cloudflare Zero Trust (Networks -> Tunnels).'))
Say ("  - " + (T 'Fjern DNS-postene for domenet ditt.' 'Remove the DNS records for your domain.'))
Say ("  - " + (T 'Si opp lisensen hvis den er betalt.' 'Cancel the license if it is paid.'))
