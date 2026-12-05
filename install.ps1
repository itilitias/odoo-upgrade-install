<#
.SYNOPSIS
  Installerer ITILITI Upgrade Panel for Odoo på Windows 10/11 med Docker Desktop (WSL2).

.DESCRIPTION
  Kjør i PowerShell (ikke som administrator trengs bare hvis Docker Desktop skal installeres):

    irm https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main/install.ps1 | iex

  Kjør den på nytt for å oppdatere filene; .env og passordene dine beholdes.
  Valg (miljøvariabler): OUP_DIR, OUP_VERSION, OUP_REGISTRY, OUP_BASE_URL, OUP_YES=1, OUP_DRY_RUN=1,
  OUP_STYLE=full|short (utfyllende forklaringer for nybegynnere, eller korte; ellers spørres du).
#>
$ErrorActionPreference = 'Stop'

# Kjør en ekstern kommando stille og gi true/false. Windows PowerShell 5.1 gjør stderr fra .exe-filer til en
# avsluttende feil når $ErrorActionPreference er 'Stop' (f.eks. «wsl --status» når WSL mangler), så vi
# slår det av bare her.
function Test-Native([string]$Exe, [string[]]$Arguments) {
  $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { & $Exe @Arguments *> $null; return ($LASTEXITCODE -eq 0) } catch { return $false } finally { $ErrorActionPreference = $old }
}

$BaseUrl = if ($env:OUP_BASE_URL) { $env:OUP_BASE_URL } else { 'https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main' }
if ($BaseUrl -notmatch '^https://' -and -not (Test-Path -LiteralPath $BaseUrl -PathType Container)) { throw 'ERROR/FEIL: OUP_BASE_URL must start with https:// (or be a local folder).' }
$Dir     = if ($env:OUP_DIR) { $env:OUP_DIR } else { Join-Path $env:USERPROFILE 'odoo-upgrade' }
$Yes     = $env:OUP_YES -eq '1'
$DryRun  = $env:OUP_DRY_RUN -eq '1'

# Språk: norsk hvis Windows er satt til norsk (eller OUP_LANG=nb), ellers engelsk. Language: Norwegian or English.
$Lang = if ($env:OUP_LANG) { $env:OUP_LANG } else { (Get-UICulture).Name }
$Nb = $Lang -match '^(nb|nn|no)'
function T($no, $en) { if ($Nb) { $no } else { $en } }

function Say($t)  { Write-Host $t }
function Warn($t) { Write-Host "$(T 'OBS' 'NOTE'): $t" -ForegroundColor Yellow }
function Die($t)  { Write-Host "$(T 'FEIL' 'ERROR'): $t" -ForegroundColor Red; Write-Host (T "Kom du ikke videre? Ta et skjermbilde av hele vinduet og send det til oss. Du kan trygt kjøre kommandoen på nytt." "Stuck? Take a screenshot of the whole window and send it to us. You can safely run the command again."); throw $t }
function Confirm-Step($q) {
  if ($Yes) { return $true }
  $a = Read-Host "$q [$(T 'J' 'Y')/n]"
  return -not ($a -match '^(n|no|nei)$')
}

# ---------------------------------------------------------------- system

if ($PSVersionTable.PSVersion.Major -lt 5) { Die (T 'Trenger PowerShell 5.1 eller nyere.' 'Needs PowerShell 5.1 or newer.') }
if (-not $IsLinux -and -not $IsMacOS) {
  $build = [Environment]::OSVersion.Version.Build
  if ($build -lt 19041) { Die (T 'Trenger Windows 10 versjon 2004 (build 19041) eller nyere, eller Windows 11.' 'Needs Windows 10 version 2004 (build 19041) or newer, or Windows 11.') }
}
if (-not [Environment]::Is64BitOperatingSystem) { Die (T 'Trenger 64-bit Windows.' 'Needs 64-bit Windows.') }


# Forklaringsnivå: full (utfyllende, standard) eller short (kort). OUP_STYLE=short|full velger uten å spørre.
$Style = if ($env:OUP_STYLE -in @('short','full')) { $env:OUP_STYLE } else { '' }
if (-not $Style) {
  $Style = 'full'
  if (-not $Yes) {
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
function Step($n, $no, $en) { Say ''; Say (T "Steg $n av 5: $no" "Step $n of 5: $en") }

Say ''
Say (T "Denne installasjonen har 5 steg:" "This installation has 5 steps:")
Say (T "  1. Sjekke at maskinen din passer" "  1. Check that your machine is suitable")
Say (T "  2. Sørge for at Docker er på plass" "  2. Make sure Docker is in place")
Say (T "  3. Laste ned filene og lage innstillinger" "  3. Download the files and create the settings")
Say (T "  4. Logge inn og laste ned panelet" "  4. Log in and download the panel")
Say (T "  5. Starte panelet" "  5. Start the panel")
Say ''
Say (T "Det tar vanligvis 5–10 minutter. Du trenger bare svare der det kommer et spørsmål. Stopper noe, kan du trygt kjøre samme kommando på nytt: den fortsetter der den slapp, og ingenting gjøres dobbelt." "It usually takes 5–10 minutes. You only need to answer where a question appears. If something stops, you can safely run the same command again: it picks up where it stopped, and nothing is done twice.")

Step 1 'Sjekke maskinen' 'Checking your machine'
Explain (T "Jeg sjekker at maskinen er ny nok og har riktig type prosessor. Dette endrer ingenting på maskinen." "I check that the machine is recent enough and has the right type of processor. This changes nothing on the machine.")
Say (T "  Maskinen passer." "  The machine is suitable.")

# ---------------------------------------------------------------- Docker

Step 2 'Docker' 'Docker'
Explain (T "Docker er et gratis program som kjører panelet i en egen, lukket boks (kalt en container) på maskinen din. Panelet trenger det, og det holder panelet adskilt fra resten av maskinen. Å installere Docker endrer ikke filene dine." "Docker is a free program that runs the panel in its own sealed box (called a container) on your machine. The panel needs it, and it keeps the panel separate from the rest of the machine. Installing Docker does not change your files.")

function Test-Admin {
  ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Show-ContinueSteps($restartFirst, $dockerInstalled = $true) {
  $n = 1
  if ($restartFirst) {
    Say (T "  $n. Start maskinen på nytt." "  $n. Restart the machine.")
    $n++
  }
  if (-not $dockerInstalled) {
    # Docker Desktop er ikke installert ennå, så det er ingenting å starte. Skriptet tilbyr å installere det neste gang.
    Say (T "  $n. Åpne PowerShell (som vanlig, ikke som administrator) og kjør denne kommandoen på nytt. Da tilbyr installasjonen å installere Docker Desktop for deg:" "  $n. Open PowerShell (normally, not as administrator) and run this command again. The installation will then offer to install Docker Desktop for you:")
    Say ''
    Say '     irm https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main/install.ps1 | iex'
    return
  }
  Say (T "  $n. Start Docker Desktop fra Start-menyen. Godta vilkårene hvis det spør." "  $n. Start Docker Desktop from the Start menu. Accept the terms if it asks.")
  Say (T '     Du trenger ingen konto hos Docker: velg å hoppe over innlogging.' '     You do not need a Docker account: choose to skip the sign-in.')
  $n++
  Say (T "  $n. Vent til Docker Desktop viser «Engine running» (grønn firkant nede til venstre)." "  $n. Wait until Docker Desktop shows `"Engine running`" (green square at the bottom left).")
  Say (T '     Første gang kan det ta et par minutter. Ber Windows deg starte maskinen på nytt, gjør det først.' '     The first time it can take a couple of minutes. If Windows asks you to restart the machine, do that first.')
  $n++
  Say (T "  $n. Lukk dette PowerShell-vinduet, åpne et nytt, og kjør denne kommandoen på nytt (installasjonen fortsetter der den slapp):" "  $n. Close this PowerShell window, open a new one, and run this command again (the installation picks up where it stopped):")
  Say ''
  Say '     irm https://raw.githubusercontent.com/itilitias/odoo-upgrade-install/main/install.ps1 | iex'
}

# Docker Desktop kjører containerne i WSL2 (Windows' innebygde virtuelle Linux). Gir true hvis skriptet må stoppe her.
function Ensure-Wsl {
  $has = $false
  if (Get-Command wsl.exe -ErrorAction SilentlyContinue) { $has = Test-Native 'wsl.exe' @('--status') }
  if ($has) { return $false }
  Say ''
  Say (T 'WSL2 er ikke slått på på denne maskinen.' 'WSL2 is not turned on on this machine.')
  Say (T 'Hva er det? Docker Desktop kjører containerne i en liten, innebygd Linux-maskin (WSL2). Windows må ha funksjonene «Windows Subsystem for Linux» og «Virtual Machine Platform» slått på for at det skal virke.' 'What is it? Docker Desktop runs the containers in a small built-in Linux machine (WSL2). Windows needs the features "Windows Subsystem for Linux" and "Virtual Machine Platform" turned on for it to work.')
  Say (T 'Hva skjer? Kommandoen «wsl --install --no-distribution» slår på disse funksjonene. Den laster ned litt fra Microsoft, installerer ingen Linux-distribusjon, og rører ikke filene dine. Maskinen må startes på nytt etterpå.' 'What happens? The command "wsl --install --no-distribution" turns these features on. It downloads a little from Microsoft, installs no Linux distribution, and does not touch your files. The machine must be restarted afterwards.')
  if (-not (Confirm-Step (T 'Slå på WSL2 nå?' 'Turn on WSL2 now?'))) {
    Say (T 'Hoppet over. Du kan gjøre det selv senere: åpne PowerShell som administrator, kjør «wsl --install --no-distribution», og start maskinen på nytt.' 'Skipped. You can do it yourself later: open PowerShell as administrator, run "wsl --install --no-distribution", and restart the machine.')
    return $false
  }
  if (-not (Test-Admin)) {
    Say (T 'Dette krever administrator. Åpne PowerShell som administrator (høyreklikk på PowerShell i Start-menyen, «Kjør som administrator») og kjør denne kommandoen på nytt.' 'This needs administrator rights. Open PowerShell as administrator (right-click PowerShell in the Start menu, "Run as administrator") and run this command again.')
    return $true
  }
  # wsl.exe skriver UTF-16; Out-Host holder utskriften utenfor returverdien til funksjonen
  $oldEnc = [Console]::OutputEncoding
  try {
    [Console]::OutputEncoding = [System.Text.Encoding]::Unicode
    & wsl.exe --install --no-distribution | Out-Host
    if ($LASTEXITCODE -ne 0) { & wsl.exe --install | Out-Host }
  } finally { [Console]::OutputEncoding = $oldEnc }
  Say ''
  Say (T 'WSL2 er slått på, men installasjonen er IKKE ferdig ennå. Slik fortsetter du:' 'WSL2 is turned on, but the installation is NOT finished yet. To continue:')
  Say ''
  Show-ContinueSteps $true ([bool](Get-Command docker -ErrorAction SilentlyContinue))
  return $true
}

$dockerOk = $false
if (Get-Command docker -ErrorAction SilentlyContinue) { $dockerOk = Test-Native 'docker' @('info') }
if (-not $dockerOk) { if (Ensure-Wsl) { return } }

$dockerCmd = Get-Command docker -ErrorAction SilentlyContinue
if (-not $dockerCmd) {
  Say (T 'Docker Desktop er ikke installert.' 'Docker Desktop is not installed.')
  Warn (T 'Docker Desktop er gratis for virksomheter med under 250 ansatte OG under 10 millioner dollar i omsetning. Ellers trengs betalt lisens.' 'Docker Desktop is free for businesses with fewer than 250 employees AND less than 10 million dollars in revenue. Otherwise a paid license is required.')
  $winget = Get-Command winget -ErrorAction SilentlyContinue
  if ($winget -and (Confirm-Step (T 'Installere Docker Desktop nå med winget?' 'Install Docker Desktop now with winget?'))) {
    winget install -e --id Docker.DockerDesktop --accept-package-agreements --accept-source-agreements
    Say ''
    Say (T 'Docker Desktop er installert, men installasjonen er IKKE ferdig ennå. Slik fortsetter du:' 'Docker Desktop is installed, but the installation is NOT finished yet. To continue:')
    Say ''
    Show-ContinueSteps $false
    return
  }
  Die (T 'Installer Docker Desktop fra https://www.docker.com/products/docker-desktop/ , start det, og kjør denne kommandoen på nytt.' 'Install Docker Desktop from https://www.docker.com/products/docker-desktop/ , start it, and run this command again.')
}

if (-not (Test-Native 'docker' @('info'))) { Die (T 'Docker svarer ikke. Start Docker Desktop (Start-menyen), vent til det sier at Docker kjører, og prøv igjen. Du trenger ingen konto hos Docker: hopp over innlogging. Sier Docker Desktop at WSL2 mangler, åpne PowerShell som administrator, kjør «wsl --install --no-distribution», og start maskinen på nytt.' 'Docker is not responding. Start Docker Desktop (Start menu), wait until it says Docker is running, and try again. You do not need a Docker account: skip the sign-in. If Docker Desktop says WSL2 is missing, open PowerShell as administrator, run "wsl --install --no-distribution", and restart the machine.') }
if (-not (Test-Native 'docker' @('compose','version'))) { Die (T '«docker compose» mangler. Oppdater Docker Desktop.' '"docker compose" is missing. Update Docker Desktop.') }

$mem = $null
$oldEap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
try { $mem = & docker info --format '{{.MemTotal}}' 2>$null } catch { } finally { $ErrorActionPreference = $oldEap }
if ($mem -and ([double]$mem / 1GB) -lt 3) {
  Warn ((T 'Docker har bare ca. {0:N1} GB minne. Anbefalt er minst 4 GB. Endre under Docker Desktop > Settings > Resources, eller i .wslconfig.' 'Docker has only about {0:N1} GB of memory. At least 4 GB is recommended. Change it under Docker Desktop > Settings > Resources, or in .wslconfig.') -f ([double]$mem / 1GB))
}
Say (T "  Docker virker." "  Docker is working.")
Warn (T 'Windows kjører containerne i en virtuell maskin (WSL2): tregere enn Linux. Bruk Linux til daglig drift.' 'Windows runs the containers in a virtual machine (WSL2): slower than Linux. Use Linux for daily operation.')

# ---------------------------------------------------------------- porter

function Port-Busy([int]$p) {
  try { return [bool](Get-NetTCPConnection -State Listen -LocalPort $p -ErrorAction SilentlyContinue) } catch { return $false }
}
function Free-Port([int]$want, [int]$fallback) {
  if (Port-Busy $want) { Warn (T "Port $want er i bruk. Bruker $fallback i stedet." "Port $want is in use. Using $fallback instead."); return $fallback }
  return $want
}

# ---------------------------------------------------------------- filer

Step 3 'Laste ned filene og lage innstillinger' 'Downloading the files and creating the settings'
Explain (T "Jeg lager mappen $Dir og legger to filer der: «docker-compose.yml» (oppskriften som forteller Docker hvordan panelet skal startes) og «.env» (innstillingene dine, med tilfeldige passord som lages her på maskinen og ikke sendes noe sted). Avinstalleringsskriptet legges i samme mappe." "I create the folder $Dir and put two files in it: «docker-compose.yml» (the recipe that tells Docker how to start the panel) and «.env» (your settings, with random passwords made here on the machine and not sent anywhere). The uninstall script goes in the same folder.")
New-Item -ItemType Directory -Force -Path $Dir | Out-Null
Set-Location $Dir
Say (T "Mappe: $Dir" "Folder: $Dir")

# Signerte filer (SEC-002): SHA256SUMS er signert med utgivernes SSH-nøkkel (ssh-keygen -Y). Den offentlige nøkkelen står her.
# Er nøkkelen ikke satt ennå, advares det og installasjonen fortsetter. Hopp over kontrollen bevisst: $env:OUP_ALLOW_UNSIGNED=1.
$SignerPubKey = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIODd1+C6rwbGdapdJO/ObO16WQdVQu2vE74SoDl0tMS/'
$SignOn = ($SignerPubKey -ne 'REPLACE_WITH_PUBLIC_KEY') -and ($env:OUP_ALLOW_UNSIGNED -ne '1')

function Get-Raw($name, $to) {
  if (Test-Path -LiteralPath $BaseUrl -PathType Container) { Copy-Item (Join-Path $BaseUrl $name) $to -Force }
  else { Invoke-WebRequest -UseBasicParsing -Uri "$BaseUrl/$name" -OutFile $to }
}

$SumDir = $null; $Sums = @{}
if ($SignOn) {
  $sk = Get-Command ssh-keygen.exe -ErrorAction SilentlyContinue
  if (-not $sk) { throw (T 'ssh-keygen (Windows-funksjonen «OpenSSH-klient») trengs for å kontrollere signaturen. Installer den, eller sett $env:OUP_ALLOW_UNSIGNED=1 på eget ansvar.' 'ssh-keygen (the Windows feature "OpenSSH Client") is needed to verify the signature. Install it, or set $env:OUP_ALLOW_UNSIGNED=1 at your own risk.') }
  $SumDir = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
  New-Item -ItemType Directory -Path $SumDir | Out-Null
  Get-Raw 'SHA256SUMS' (Join-Path $SumDir 'SHA256SUMS')
  Get-Raw 'SHA256SUMS.sig' (Join-Path $SumDir 'SHA256SUMS.sig')
  [System.IO.File]::WriteAllText((Join-Path $SumDir 'allowed_signers'), "oup-release $SignerPubKey`n", (New-Object System.Text.UTF8Encoding($false)))
  $p = Start-Process -FilePath $sk.Source -ArgumentList @('-Y','verify','-f',(Join-Path $SumDir 'allowed_signers'),'-I','oup-release','-n','oup-install','-s',(Join-Path $SumDir 'SHA256SUMS.sig')) `
        -RedirectStandardInput (Join-Path $SumDir 'SHA256SUMS') -RedirectStandardOutput (Join-Path $SumDir 'out.txt') -RedirectStandardError (Join-Path $SumDir 'err.txt') -NoNewWindow -Wait -PassThru
  if ($p.ExitCode -ne 0) { throw (T 'Signaturen på filene stemmer ikke. Installasjonen er stoppet fordi filene kan være endret.' 'The signature on the files does not match. The installation was stopped because the files may have been changed.') }
  foreach ($l in (Get-Content (Join-Path $SumDir 'SHA256SUMS') -Encoding UTF8)) { if ($l -match '^([0-9a-f]{64})\s+\*?(.+)$') { $Sums[$Matches[2]] = $Matches[1] } }
  Say (T 'Signaturen er kontrollert.' 'Signature verified.')
} else {
  Write-Warning (T 'Filene er ikke kontrollert mot en signatur.' 'The files are not verified against a signature.')
}

function Get-RepoFile($name) {
  $tmp = "$name.new"
  Get-Raw $name $tmp
  if ($SignOn) {
    $got = (Get-FileHash -Algorithm SHA256 -LiteralPath $tmp).Hash.ToLower()
    if (-not $Sums.ContainsKey($name) -or $Sums[$name] -ne $got) { Remove-Item -Force $tmp; throw (T "Kontrollsummen for $name stemmer ikke med den signerte listen." "The checksum for $name does not match the signed list.") }
  }
  Move-Item -Force $tmp $name
}
Get-RepoFile 'docker-compose.yml'
Get-RepoFile 'uninstall.ps1'  # ligger i mappen, så den kan kjøres derfra
if (-not (Test-Path .env.example)) { Get-RepoFile '.env.example' }
if (-not (Test-Path .env.example.en)) { Get-RepoFile '.env.example.en' }

function New-Secret([int]$len) {
  $bytes = New-Object byte[] 48
  $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
  $rng.GetBytes($bytes); $rng.Dispose()
  return (($bytes | ForEach-Object { $_.ToString('x2') }) -join '').Substring(0, $len)
}

if (Test-Path .env) {
  Say (T 'Fant .env fra før: passordene beholdes.' 'Found an existing .env: the passwords are kept.')
} else {
  $http  = Free-Port 80 8080
  $https = Free-Port 443 8443
  $panel = Free-Port 8100 8101
  # Malen følger språket (norsk eller engelsk). -Encoding UTF8: Windows PowerShell 5.1 leser ellers filer uten BOM som ANSI, og æøå blir ødelagt i .env
  $tpl = if ($Nb) { '.env.example' } else { '.env.example.en' }
  $lines = foreach ($l in (Get-Content $tpl -Encoding UTF8)) {
    if     ($l -like 'POSTGRES_PASSWORD=*') { 'POSTGRES_PASSWORD=' + (New-Secret 40) }
    elseif ($l -like 'SECRET_KEY=*')        { 'SECRET_KEY=' + (New-Secret 64) }
    elseif ($l -like 'SETUP_CODE=*')        { 'SETUP_CODE=' + (New-Secret 16) }
    else { $l }
  }
  $tunnel = $env:OUP_TUNNEL_TOKEN
  if (-not $tunnel -and -not $Yes) {
    Explain (T "Cloudflare Tunnel er en gratis tjeneste fra Cloudflare som gir panelet en egen nettadresse med HTTPS uten at du må åpne porter i brannmuren. Du trenger det ikke for å prøve panelet: trykk bare Enter for å hoppe over. Du kan legge det inn senere." "Cloudflare Tunnel is a free service from Cloudflare that gives the panel its own web address with HTTPS without you opening ports in the firewall. You do not need it to try the panel: just press Enter to skip. You can add it later.")
    Say (T 'Valgfritt: Cloudflare Tunnel (anbefalt) gir adresser og HTTPS uten at du åpner porter. Lag en tunnel i Cloudflare Zero Trust og lim inn tokenet her. Trykk Enter for å hoppe over.' 'Optional: Cloudflare Tunnel (recommended) gives you addresses and HTTPS without opening ports. Create a tunnel in Cloudflare Zero Trust and paste the token here. Press Enter to skip.')
    $tunnel = Read-Host (T 'Tunnel-token' 'Tunnel token')
  }
  $extra = @()
  if ($tunnel) { $extra += 'COMPOSE_PROFILES=tunnel'; $extra += "CLOUDFLARE_TUNNEL_TOKEN=$tunnel"; $extra += 'INSTANCE_DOMAIN_HTTPS=cloudflare' }
  if ($http  -ne 80)   { $extra += "HTTP_PORT=$http" }
  if ($https -ne 443)  { $extra += "HTTPS_PORT=$https" }
  if ($panel -ne 8100) { $extra += "PANEL_PORT=$panel" }
  if ($env:OUP_BIND_ADDR) { $extra += "BIND_ADDR=$($env:OUP_BIND_ADDR)" }
  if ($env:OUP_VERSION)  { $extra += "OUP_VERSION=$($env:OUP_VERSION)" }
  if ($env:OUP_REGISTRY) { $extra += "OUP_REGISTRY=$($env:OUP_REGISTRY)" }
  # UTF-8 uten BOM og med LF: Docker Compose tåler ikke BOM i .env
  [System.IO.File]::WriteAllText((Join-Path $Dir '.env'), ((@($lines) + $extra) -join "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))
  Say (T 'Laget .env med tilfeldige passord.' 'Created .env with random passwords.')
}

if ($DryRun) { Say (T "Prøvekjøring: filene er laget i $Dir, men ingenting er lastet ned eller startet." "Dry run: the files are created in $Dir, but nothing has been downloaded or started."); return }

# ---------------------------------------------------------------- bilderegister

Step 4 'Logge inn og laste ned panelet' 'Logging in and downloading the panel'
Explain (T "Panelet leveres som ferdige «bilder» (pakker) fra ITILITI-Labs sitt eget register. Du trenger en lisensnøkkel for å hente dem, og det finnes en gratis nøkkel. Nøkkelen sendes bare til ITILITI-Labs. Nedlastingen er på flere GB og kan ta noen minutter første gang, så ikke lukk vinduet." "The panel is delivered as ready-made «images» (packages) from ITILITI-Labs' own registry. You need a license key to fetch them, and a free key exists. The key is only sent to ITILITI-Labs. The download is several GB and can take a few minutes the first time, so do not close the window.")
$Reg = if ($env:OUP_REGISTRY) { $env:OUP_REGISTRY } else { 'license.itilitilabs.com' }
$RegHost = ($Reg -split '/')[0]
if ($RegHost -in @('license.itilitilabs.com', 'license.labcore.no')) {
  $cfg = Join-Path $env:USERPROFILE '.docker\config.json'
  $loggedIn = (Test-Path $cfg) -and ((Get-Content $cfg -Raw) -match [regex]::Escape("`"$RegHost`""))
  if (-not $loggedIn) {
    $Key = $env:OUP_LICENSE_KEY
    if (-not $Key -and -not $Yes) {
      Explain (T "En lisensnøkkel ser slik ut: OUP-XXXX-XXXX-XXXX-XXXX. Lim den inn (høyreklikk i vinduet) og trykk Enter." "A license key looks like this: OUP-XXXX-XXXX-XXXX-XXXX. Paste it (right-click in the window) and press Enter.")
      Say (T "Bildene hentes fra et privat register og krever en nøkkel. Har du ikke en, få en gratis her: https://$RegHost/gratis" "The images come from a private registry and need a key. If you do not have one, get a free key here: https://$RegHost/gratis")
      $Key = Read-Host (T 'Lisensnøkkel (OUP-...)' 'License key (OUP-...)')
    }
    if (-not $Key) { Die (T "Lisensnøkkel mangler. Sett `$env:OUP_LICENSE_KEY og kjør på nytt. Gratisnøkkel: https://$RegHost/gratis" "License key is missing. Set `$env:OUP_LICENSE_KEY and run again. Free key: https://$RegHost/gratis") }
    $oldEap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $Key | & docker login $RegHost -u lisens --password-stdin *> $null } catch { } finally { $ErrorActionPreference = $oldEap }
    if ($LASTEXITCODE -ne 0) { Die (T 'Innloggingen i registeret feilet. Sjekk nøkkelen (og at lisensen ikke er utløpt).' 'Login to the registry failed. Check the key (and that the license has not expired).') }
    Say (T 'Innlogget i registeret.' 'Logged in to the registry.')
  }
}

# ---------------------------------------------------------------- start

Say (T 'Laster ned bildene (første gang tar det noen minutter) ...' 'Downloading the images (the first time takes a few minutes) ...')
& docker compose pull
if ($LASTEXITCODE -ne 0) { Die (T 'Kunne ikke laste ned bildene.' 'Could not download the images.') }
Step 5 'Starte panelet' 'Starting the panel'
Explain (T "Nå starter jeg panelet og venter til det svarer. Det tar vanligvis under et minutt. Svarer det ikke innen to minutter, får du beskjed om hva du kan gjøre." "Now I start the panel and wait until it responds. It usually takes under a minute. If it does not respond within two minutes, you are told what you can do.")
& docker compose up -d
if ($LASTEXITCODE -ne 0) { Die (T 'Kunne ikke starte tjenestene. Se: docker compose logs' 'Could not start the services. See: docker compose logs') }

function Env-Value($key, $default) {
  $m = Select-String -Path .env -Pattern "^$key=(.*)$" | Select-Object -Last 1
  if ($m) { return $m.Matches[0].Groups[1].Value } else { return $default }
}
$port = Env-Value 'PANEL_PORT' '8100'
Say (T 'Venter på at panelet starter ...' 'Waiting for the panel to start ...')
$ok = $false
for ($i = 0; $i -lt 60 -and -not $ok; $i++) {
  try { $r = Invoke-WebRequest -UseBasicParsing -Uri "http://127.0.0.1:$port/healthz" -TimeoutSec 3; $ok = ($r.StatusCode -eq 200) }
  catch { Start-Sleep -Seconds 2 }
}
if (-not $ok) { Die (T "Panelet svarer ikke etter 2 minutter. Se: cd $Dir ; docker compose logs panel" "The panel does not respond after 2 minutes. See: cd $Dir ; docker compose logs panel") }

$code = Env-Value 'SETUP_CODE' ''
Say ''
Say (T 'Ferdig. Åpne panelet og gjør oppsettet:' 'Done. Open the panel and complete the setup:')
Say "    http://localhost:$port"
Say ''
if (Select-String -Path .env -Pattern '^CLOUDFLARE_TUNNEL_TOKEN=.' -Quiet) {
  Say (T 'Cloudflare Tunnel er slått på. I Cloudflare legger du til et vertsnavn (for eksempel *.firma.no) med tjeneste http://caddy:80.' 'Cloudflare Tunnel is on. In Cloudflare, add a hostname (for example *.company.com) with service http://caddy:80.')
}
Say (T "Oppsettskode (trengs første gang): $code" "Setup code (needed the first time): $code")
Say (T "Koden står også i $Dir\.env. Oppdatere senere: cd $Dir ; docker compose pull ; docker compose up -d" "The code is also in $Dir\.env. To update later: cd $Dir ; docker compose pull ; docker compose up -d")

Say ''
Say (T "Avinstallere senere: cd $Dir ; powershell -ExecutionPolicy Bypass -File .\uninstall.ps1  (legg til -Purge for å slette alle data også). Uten -ExecutionPolicy Bypass blokkerer Windows ofte skriptet." "To uninstall later: cd $Dir ; powershell -ExecutionPolicy Bypass -File .\uninstall.ps1  (add -Purge to delete all data too). Without -ExecutionPolicy Bypass Windows often blocks the script.")
if ($Full) {
  Say ''
  Say (T "Slik gjør du nå:" "What to do now:")
  Say (T "  1. Åpne adressen over i nettleseren på denne maskinen." "  1. Open the address above in the browser on this machine.")
  Say (T "  2. Skriv inn oppsettskoden. Den brukes bare første gang, og sørger for at det er du som setter opp panelet." "  2. Enter the setup code. It is only used the first time, and makes sure it is you who sets up the panel.")
  Say (T "  3. Følg veiviseren i panelet. Den guider deg videre." "  3. Follow the wizard in the panel. It guides you further.")
}
