# ITAjutor Diagnostic - colectori: un colector (functie) per categorie, fiecare cu MaxEvents, try/catch propriu
# si buget de timp impus de Invoke-ItaColector. Un colector intoarce: [pscustomobject]@{ Evenimente; Acum }.

function Get-ItaSursa {
    # Sursele de evenimente. Verificat = $false => NEVERIFICAT (ID/provider/indexuri dupa documentatie,
    # neconfirmate pe un PC real). tools\Test-ItaProviders.ps1 le verifica pe Windows din manifestele providerilor.
    [CmdletBinding()]
    param([string]$Categorie)
    $s = @(
        @{ Cat = 'Restart'; Log = 'System'; Provider = 'Microsoft-Windows-Kernel-Power'; Id = @(41); Verificat = $true }
        @{ Cat = 'Restart'; Log = 'System'; Provider = 'EventLog'; Id = @(6005, 6006, 6008); Verificat = $true }
        @{ Cat = 'Restart'; Log = 'System'; Provider = 'User32'; Id = @(1074); Verificat = $true }
        # BugCheck: provider Microsoft-Windows-WER-SystemErrorReporting, sursa afisata "BugCheck"; filtram dupa ID si verificam numele.
        @{ Cat = 'Restart'; Log = 'System'; Id = @(1001); DoarProvider = @('Microsoft-Windows-WER-SystemErrorReporting', 'BugCheck'); Verificat = $true }
        @{ Cat = 'Aplicatii'; Log = 'Application'; Provider = 'Application Error'; Id = @(1000); Verificat = $true }
        @{ Cat = 'Aplicatii'; Log = 'Application'; Provider = 'Application Hang'; Id = @(1002); Verificat = $true }
        @{ Cat = 'Aplicatii'; Log = 'Application'; Provider = '.NET Runtime'; Id = @(1026); Verificat = $true }
        @{ Cat = 'Aplicatii'; Log = 'Application'; Provider = 'Windows Error Reporting'; Id = @(1001); Verificat = $true }
        @{ Cat = 'Servicii'; Log = 'System'; Provider = 'Service Control Manager'; Id = @(7000, 7009, 7023, 7031, 7034); Verificat = $true }
        # Imprimare: toate erorile/avertismentele din PrintService/Admin (808 modul driver, 372 document esuat etc.).
        @{ Cat = 'Imprimare'; Log = 'Microsoft-Windows-PrintService/Admin'; Nivel = @(1, 2, 3); Verificat = $true }
        @{ Cat = 'Retea'; Log = 'System'; Provider = 'Tcpip'; Id = @(4199); Verificat = $true }
        # NEVERIFICAT: ID-urile Dhcp-Client difera intre versiuni; colectam erorile/avertismentele dupa nivel.
        @{ Cat = 'Retea'; Log = 'System'; Provider = 'Microsoft-Windows-Dhcp-Client'; Nivel = @(1, 2, 3); Verificat = $false }  # NEVERIFICAT
        @{ Cat = 'Retea'; Log = 'Microsoft-Windows-WLAN-AutoConfig/Operational'; Provider = 'Microsoft-Windows-WLAN-AutoConfig'; Id = @(8003); Verificat = $true }
        # NEVERIFICAT: "link down" generic. Driverele placilor (e1dexpress 27 etc.) au ID-uri proprii, neacoperite.
        @{ Cat = 'Retea'; Log = 'System'; Provider = 'Microsoft-Windows-NDIS'; Id = @(10400); Verificat = $false }  # NEVERIFICAT
        @{ Cat = 'Retea'; Log = 'Microsoft-Windows-NetworkProfile/Operational'; Provider = 'Microsoft-Windows-NetworkProfile'; Id = @(10001); Verificat = $false }  # NEVERIFICAT
        @{ Cat = 'Disc'; Log = 'System'; Provider = 'disk'; Id = @(7, 51, 153); Verificat = $true }
        # NEVERIFICAT: 129 e scris de driverul miniport (storahci, stornvme, iaStor...); excludem Microsoft-Windows-* (ex. Time-Service 129).
        @{ Cat = 'Disc'; Log = 'System'; Id = @(129); FaraProvider = @('Microsoft-Windows-*'); Verificat = $false }  # NEVERIFICAT
        @{ Cat = 'Disc'; Log = 'System'; Id = @(55, 98); Nivel = @(1, 2, 3); DoarProvider = @('*Ntfs*'); Verificat = $true }
        @{ Cat = 'Instalari'; Log = 'Application'; Provider = 'MsiInstaller'; Id = @(11707, 11724); Verificat = $true }
        @{ Cat = 'Instalari'; Log = 'System'; Provider = 'Microsoft-Windows-WindowsUpdateClient'; Id = @(19, 20); Verificat = $true }
        # NEVERIFICAT: ordinea Properties in UserPnp 20001 (extragem .inf si ID dispozitiv cu regex).
        @{ Cat = 'Instalari'; Log = 'System'; Provider = 'Microsoft-Windows-UserPnp'; Id = @(20001); Verificat = $false }  # NEVERIFICAT
        @{ Cat = 'Instalari'; Log = 'System'; Provider = 'Service Control Manager'; Id = @(7045); Verificat = $true }
        @{ Cat = 'Dispozitive'; Log = 'Microsoft-Windows-Kernel-PnP/Configuration'; Provider = 'Microsoft-Windows-Kernel-PnP'; Id = @(400, 410); Verificat = $true }
        @{ Cat = 'Cont'; Log = 'Security'; Provider = 'Microsoft-Windows-Security-Auditing'; Id = @(4624); LogonType = @(2, 7, 10); Verificat = $true }
        @{ Cat = 'Cont'; Log = 'Security'; Provider = 'Microsoft-Windows-Security-Auditing'; Id = @(4625, 4740); Verificat = $true }
        @{ Cat = 'Ora'; Log = 'System'; Provider = 'Microsoft-Windows-Kernel-General'; Id = @(1); Verificat = $true }
        @{ Cat = 'GPO'; Log = 'System'; Provider = 'Microsoft-Windows-GroupPolicy'; Nivel = @(1, 2, 3); Verificat = $true }
    )
    if ($Categorie) { $s = @($s | Where-Object { $_.Cat -eq $Categorie }) }
    $s
}

function Get-ItaWinEvent {
    # Singurul loc care apeleaza Get-WinEvent: filtrare pe server (FilterHashtable; XPath doar pentru LogonType),
    # StartTime si MaxEvents. Niciodata Get-EventLog, niciodata Where-Object pe tot jurnalul.
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Sursa, [Parameter(Mandatory)][datetime]$De, [int]$Max = 300)
    try {
        if ($Sursa.LogonType) {
            # In PS 5.1 FilterHashtable nu filtreaza sigur pe campuri EventData => XPath (tot filtrare pe server).
            $ids = (@($Sursa.Id) | ForEach-Object { "EventID=$_" }) -join ' or '
            $lt = (@($Sursa.LogonType) | ForEach-Object { "Data[@Name='LogonType']='$_'" }) -join ' or '
            $dela = $De.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [Globalization.CultureInfo]::InvariantCulture)
            $xp = "*[System[($ids) and TimeCreated[@SystemTime>='$dela']]] and *[EventData[$lt]]"
            $rez = @(Get-WinEvent -LogName $Sursa.Log -FilterXPath $xp -MaxEvents $Max -ErrorAction Stop)
        }
        else {
            $fh = @{ LogName = $Sursa.Log; StartTime = $De }
            if ($Sursa.Provider) { $fh.ProviderName = $Sursa.Provider }
            if ($Sursa.Id) { $fh.Id = $Sursa.Id }
            if ($Sursa.Nivel) { $fh.Level = $Sursa.Nivel }
            $rez = @(Get-WinEvent -FilterHashtable $fh -MaxEvents $Max -ErrorAction Stop)
        }
    }
    catch {
        $fq = [string]$_.FullyQualifiedErrorId
        if ($fq -like 'NoMatchingEventsFound*') { return }
        if ($fq -like 'NoMatchingLogsFound*' -or $fq -like 'NoMatchingProvidersFound*') {
            Write-Verbose "Sursa absenta pe acest PC: $($Sursa.Log) $($Sursa.Provider)"
            return
        }
        throw
    }
    # Post-filtru doar pe setul mic deja filtrat dupa ID (provider cu nume variabil).
    if ($Sursa.DoarProvider) { $rez = @($rez | Where-Object { $pr = $_.ProviderName; @($Sursa.DoarProvider | Where-Object { $pr -like $_ }).Count -gt 0 }) }
    if ($Sursa.FaraProvider) { $rez = @($rez | Where-Object { $pr = $_.ProviderName; @($Sursa.FaraProvider | Where-Object { $pr -like $_ }).Count -eq 0 }) }
    $rez
}

function Get-ItaEvenimentCategorie {
    # Toate sursele unei categorii -> model comun. O sursa care pica = avertisment; toate picate = exceptie.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Categorie, [Parameter(Mandatory)][datetime]$De, [int]$Max = 300, [hashtable]$Context = @{}, [switch]$Detaliat)
    $surse = @(Get-ItaSursa -Categorie $Categorie)
    $ctx = $Context.Clone()
    $ctx.Categorie = $Categorie
    $esecuri = 0
    $prima = ''
    foreach ($s in $surse) {
        try {
            foreach ($rec in @(Get-ItaWinEvent -Sursa $s -De $De -Max $Max)) { ConvertFrom-ItaRecord -Record $rec -Context $ctx -Detaliat:$Detaliat }
        }
        catch {
            $esecuri++
            if (-not $prima) { $prima = $_.Exception.Message }
            Write-Error ('{0} {1} {2}: {3}' -f $s.Log, $s.Provider, (@($s.Id) -join ','), $_.Exception.Message)
        }
    }
    if ($surse.Count -gt 0 -and $esecuri -eq $surse.Count) { throw "nicio sursa disponibila ($prima)" }
}

# ---------- ajutoare pentru FOTOGRAFIA ACUM (mici, ca sa poata fi inlocuite in teste) ----------

function Test-ItaPing {
    # Ping local cu timeout (Test-Connection din 5.1 nu are timeout).
    [CmdletBinding()]
    [OutputType([bool])]
    param([string]$Tinta, [int]$TimeoutMs = 1000)
    if (-not $Tinta) { return $false }
    $ping = New-Object System.Net.NetworkInformation.Ping
    try { return ($ping.Send($Tinta, $TimeoutMs).Status -eq [System.Net.NetworkInformation.IPStatus]::Success) }
    catch { return $false }
    finally { $ping.Dispose() }
}

function Test-ItaDnsServer {
    # Interogare DNS locala catre serverul DNS configurat. $null = nu se poate testa pe acest sistem.
    [CmdletBinding()]
    param([string]$Nume, [string]$Server)
    if (-not (Get-Command -Name Resolve-DnsName -ErrorAction SilentlyContinue)) { return $null }
    try { $null = Resolve-DnsName -Name $Nume -Server $Server -DnsOnly -QuickTimeout -Type A -ErrorAction Stop; return $true }
    catch { return $false }
}

function Invoke-ItaExe {
    # Ruleaza un executabil de sistem cu timeout (procesul e oprit daca depaseste). Intoarce stdout sau $null.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Fisier, [string]$Argumente = '', [int]$TimeoutMs = 4000)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Fisier
    $psi.Arguments = $Argumente
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.CreateNoWindow = $true
    $pr = [System.Diagnostics.Process]::Start($psi)
    $citire = $pr.StandardOutput.ReadToEndAsync()
    if (-not $pr.WaitForExit($TimeoutMs)) {
        try { $pr.Kill() } catch { Write-Verbose "Nu am putut opri $Fisier" }
        return $null
    }
    $citire.Result
}

function Get-ItaUnitatiMapate {
    # Unitatile de retea persistente ale utilizatorilor logati (HKU\<SID>\Network\<litera>\RemotePath).
    [CmdletBinding()]
    param()
    foreach ($sid in @(Get-ChildItem -Path 'Registry::HKEY_USERS' -ErrorAction Stop | Where-Object { $_.PSChildName -match '^S-1-5-21-[\d-]+$' })) {
        foreach ($k in @(Get-ChildItem -Path ('Registry::HKEY_USERS\' + $sid.PSChildName + '\Network') -ErrorAction SilentlyContinue)) {
            $cale = (Get-ItemProperty -Path $k.PSPath -Name RemotePath -ErrorAction SilentlyContinue).RemotePath
            [pscustomobject]@{ Litera = ($k.PSChildName.ToUpperInvariant() + ':'); Cale = [string]$cale }
        }
    }
}

function Test-ItaRestartInAsteptare {
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    (Test-Path -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
    (Test-Path -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
}

function Get-ItaProcesCpu {
    # CPU% real pe un esantion scurt (doua citiri Get-Process). Doar nume proces + CPU + RAM: fara titluri de ferestre.
    [CmdletBinding()]
    param([int]$EsantionMs = 500)
    $t0 = @{}
    foreach ($pr in @(Get-Process)) {
        try { $t0[$pr.Id] = $pr.TotalProcessorTime.TotalMilliseconds } catch { $t0[$pr.Id] = $null }
    }
    Start-Sleep -Milliseconds $EsantionMs
    $nuclee = [Environment]::ProcessorCount
    foreach ($pr in @(Get-Process)) {
        if ($pr.Id -eq 0) { continue }
        $cpu = 0
        try { if ($null -ne $t0[$pr.Id]) { $cpu = ($pr.TotalProcessorTime.TotalMilliseconds - $t0[$pr.Id]) * 100 / ($EsantionMs * $nuclee) } }
        catch { $cpu = 0 }
        [pscustomobject]@{ Nume = $pr.ProcessName; Cpu = [math]::Round($cpu); RamMB = [math]::Round($pr.WorkingSet64 / 1MB) }
    }
}

# ---------- colectorii (un colector = o categorie) ----------

function Get-ItaColRestart {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Semnatura comuna a colectorilor: runner-ul trimite aceiasi parametri (De, Max, Config, Detaliat) tuturor.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][datetime]$De, [int]$Max = 300, [hashtable]$Config = @{}, [switch]$Detaliat)
    $ev = @()
    try { $ev = @(Get-ItaEvenimentCategorie -Categorie 'Restart' -De $De -Max $Max -Detaliat:$Detaliat) } catch { Write-Error $_.Exception.Message }
    $acum = @{}
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -Property LastBootUpTime -OperationTimeoutSec 5 -ErrorAction Stop
        $ore = ((Get-Date) - $os.LastBootUpTime).TotalHours
        $acum.UptimeOre = [math]::Round($ore, 1)
        $acum.UptimeZile = [math]::Round($ore / 24, 1)
    }
    catch { Write-Error "uptime: $($_.Exception.Message)" }
    try { $acum.RestartInAsteptare = [bool](Test-ItaRestartInAsteptare) } catch { Write-Error "restart in asteptare: $($_.Exception.Message)" }
    [pscustomobject]@{ Evenimente = $ev; Acum = $acum }
}

function Get-ItaColAplicatii {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Semnatura comuna a colectorilor: runner-ul trimite aceiasi parametri (De, Max, Config, Detaliat) tuturor.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][datetime]$De, [int]$Max = 300, [hashtable]$Config = @{}, [switch]$Detaliat)
    [pscustomobject]@{ Evenimente = @(Get-ItaEvenimentCategorie -Categorie 'Aplicatii' -De $De -Max $Max -Detaliat:$Detaliat); Acum = @{} }
}

function Get-ItaColServicii {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Semnatura comuna a colectorilor: runner-ul trimite aceiasi parametri (De, Max, Config, Detaliat) tuturor.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][datetime]$De, [int]$Max = 300, [hashtable]$Config = @{}, [switch]$Detaliat)
    $acum = @{}
    $harta = @{}
    try {
        $svc = @(Get-CimInstance -ClassName Win32_Service -Property Name, DisplayName, StartMode, State -OperationTimeoutSec 8 -ErrorAction Stop)
        foreach ($s in $svc) { $harta[[string]$s.Name] = [string]$s.Name; if ($s.DisplayName) { $harta[[string]$s.DisplayName] = [string]$s.Name } }
        $ignorate = @($Config.ServiciiIgnorate)
        $acum.ServiciiAutoOprite = @($svc | Where-Object { $_.StartMode -eq 'Auto' -and $_.State -ne 'Running' } |
                Where-Object { $n = $_.Name; @($ignorate | Where-Object { $n -like $_ }).Count -eq 0 } | ForEach-Object { [string]$_.Name })
    }
    catch { Write-Error "servicii: $($_.Exception.Message)" }
    $ev = @()
    try { $ev = @(Get-ItaEvenimentCategorie -Categorie 'Servicii' -De $De -Max $Max -Context @{ ServiceMap = $harta; ServiciiIgnorate = @($Config.ServiciiIgnorate) } -Detaliat:$Detaliat) } catch { Write-Error $_.Exception.Message }
    [pscustomobject]@{ Evenimente = $ev; Acum = $acum }
}

function Get-ItaColImprimare {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Semnatura comuna a colectorilor: runner-ul trimite aceiasi parametri (De, Max, Config, Detaliat) tuturor.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][datetime]$De, [int]$Max = 300, [hashtable]$Config = @{}, [switch]$Detaliat)
    $acum = @{}
    $ctx = @{ Imprimante = @() }
    try {
        $sp = Get-CimInstance -ClassName Win32_Service -Filter "Name='Spooler'" -Property State -OperationTimeoutSec 5 -ErrorAction Stop
        $acum.Spooler = [string]$sp.State
        $acum.SpoolerRuleaza = ($sp.State -eq 'Running')
    }
    catch { Write-Error "spooler: $($_.Exception.Message)" }
    try {
        $imp = @(Get-CimInstance -ClassName Win32_Printer -Property Name, WorkOffline, PrinterStatus -OperationTimeoutSec 8 -ErrorAction Stop)
        $ctx.Imprimante = @($imp | ForEach-Object { [string]$_.Name })
        $acum.ImprimanteOffline = @($imp | Where-Object { $_.WorkOffline -or $_.PrinterStatus -eq 7 } | ForEach-Object { [string]$_.Name })
    }
    catch { Write-Error "imprimante: $($_.Exception.Message)" }
    try {
        # NU cerem proprietatea Document a joburilor: numele documentului poate identifica pacientul.
        $joburi = @(Get-CimInstance -ClassName Win32_PrintJob -Property Name, TimeSubmitted, StatusMask -OperationTimeoutSec 8 -ErrorAction Stop)
        $prag = 10
        if ($Config.Praguri -and $Config.Praguri.CoadaBlocataMinute) { $prag = [int]$Config.Praguri.CoadaBlocataMinute }
        $acumOra = Get-Date
        # StatusMask: 1 pauza, 2 eroare, 32 offline, 64 fara hartie, 512 blocat, 1024 interventie necesara
        $blocate = @($joburi | Where-Object { ($acumOra - $_.TimeSubmitted).TotalMinutes -gt $prag -or ($_.StatusMask -band 0x663) })
        $grupe = @($blocate | Group-Object { $n = [string]$_.Name; $i = $n.LastIndexOf(','); if ($i -gt 0) { $n.Substring(0, $i) } else { $n } })
        $acum.CoziBlocate = @($grupe | ForEach-Object { $_.Name })
        $acum.CoziBlocateText = @($grupe | ForEach-Object {
                $vechi = ($_.Group | Sort-Object TimeSubmitted | Select-Object -First 1).TimeSubmitted
                '{0} ({1} joburi, {2} min)' -f $_.Name, $_.Count, [math]::Round(($acumOra - $vechi).TotalMinutes)
            })
    }
    catch { Write-Error "cozi imprimare: $($_.Exception.Message)" }
    $ev = @()
    try { $ev = @(Get-ItaEvenimentCategorie -Categorie 'Imprimare' -De $De -Max $Max -Context $ctx -Detaliat:$Detaliat) } catch { Write-Error $_.Exception.Message }
    [pscustomobject]@{ Evenimente = $ev; Acum = $acum }
}

function Get-ItaColRetea {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Semnatura comuna a colectorilor: runner-ul trimite aceiasi parametri (De, Max, Config, Detaliat) tuturor.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][datetime]$De, [int]$Max = 300, [hashtable]$Config = @{}, [switch]$Detaliat)
    $ev = @()
    try { $ev = @(Get-ItaEvenimentCategorie -Categorie 'Retea' -De $De -Max $Max -Detaliat:$Detaliat) } catch { Write-Error $_.Exception.Message }
    $acum = @{}
    $ipv4 = '^\d{1,3}(\.\d{1,3}){3}$'
    try {
        $cfg = @(Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=TRUE' -Property IPAddress, DefaultIPGateway, DNSServerSearchOrder -OperationTimeoutSec 5 -ErrorAction Stop)
        $principal = @($cfg | Where-Object { $_.DefaultIPGateway }) + @($cfg) | Select-Object -First 1
        $acum.Ip = [string](@($principal.IPAddress | Where-Object { $_ -match $ipv4 }) | Select-Object -First 1)
        $acum.IpApipa = ($acum.Ip -like '169.254.*')
        $acum.Gateway = [string](@($principal.DefaultIPGateway | Where-Object { $_ -match $ipv4 }) | Select-Object -First 1)
        $acum.Dns = @($principal.DNSServerSearchOrder | Where-Object { $_ })
        # Fara gateway (cablu scos, Wi-Fi oprit, DHCP cazut) e un fapt separat: "gateway-ul nu raspunde" ar fi fals.
        $acum.FaraGateway = (-not $acum.Gateway)
        if ($acum.Gateway) { $acum.GatewayRaspunde = Test-ItaPing -Tinta $acum.Gateway }
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -Property Domain, PartOfDomain -OperationTimeoutSec 5 -ErrorAction Stop
        if ($cs.PartOfDomain -and $acum.Dns.Count -gt 0) {
            $rasp = Test-ItaDnsServer -Nume ([string]$cs.Domain) -Server ([string]$acum.Dns[0])
            if ($null -ne $rasp) { $acum.DnsRaspunde = $rasp }
        }
        # Ping-ul spre gateway poate fi blocat de firewall: daca serverul DNS raspunde, reteaua merge.
        $acum.GatewayCazut = ($acum.GatewayRaspunde -eq $false -and $acum.DnsRaspunde -ne $true)
    }
    catch { Write-Error "IP/gateway/DNS: $($_.Exception.Message)" }
    try {
        $servere = @{}
        $toate = @(); $deconectate = @()
        foreach ($u in @(Get-ItaUnitatiMapate)) {
            if ($u.Cale -notmatch '^\\\\([^\\]+)\\') { continue }
            $srv = $matches[1]
            if (-not $servere.ContainsKey($srv)) {
                if ($servere.Count -ge 4) { continue }
                $servere[$srv] = Test-ItaPing -Tinta $srv
            }
            $stare = 'OK'
            if (-not $servere[$srv]) { $stare = 'NU RASPUNDE'; $deconectate += "$($u.Litera) $($u.Cale)" }
            $toate += "$($u.Litera) $($u.Cale) $stare"
        }
        $acum.UnitatiRetea = $toate
        $acum.UnitatiDeconectate = $deconectate
    }
    catch { Write-Error "unitati de retea: $($_.Exception.Message)" }
    [pscustomobject]@{ Evenimente = $ev; Acum = $acum }
}

function Get-ItaColDisc {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Semnatura comuna a colectorilor: runner-ul trimite aceiasi parametri (De, Max, Config, Detaliat) tuturor.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][datetime]$De, [int]$Max = 300, [hashtable]$Config = @{}, [switch]$Detaliat)
    $ev = @()
    try { $ev = @(Get-ItaEvenimentCategorie -Categorie 'Disc' -De $De -Max $Max -Detaliat:$Detaliat) } catch { Write-Error $_.Exception.Message }
    $acum = @{}
    try {
        $ld = @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -Property DeviceID, Size, FreeSpace -OperationTimeoutSec 5 -ErrorAction Stop)
        $sd = $env:SystemDrive
        if (-not $sd) { $sd = 'C:' }
        $acum.Discuri = @($ld | Where-Object { $_.Size -gt 0 } | ForEach-Object { '{0} {1}% liber ({2} GB)' -f $_.DeviceID, [math]::Round(100 * $_.FreeSpace / $_.Size), [math]::Round($_.FreeSpace / 1GB, 1) })
        $sis = @($ld | Where-Object { $_.DeviceID -eq $sd -and $_.Size -gt 0 }) | Select-Object -First 1
        if ($sis) {
            $acum.DiscSistem = $sd
            $acum.DiscSistemLiberProcent = [math]::Round(100 * $sis.FreeSpace / $sis.Size)
            $acum.DiscSistemLiberGB = [math]::Round($sis.FreeSpace / 1GB, 1)
        }
    }
    catch { Write-Error "spatiu disc: $($_.Exception.Message)" }
    try {
        # Starea SMART raportata de Windows (Win32_DiskDrive.Status): 'Pred Fail' = defect anuntat.
        $dd = @(Get-CimInstance -ClassName Win32_DiskDrive -Property Model, Status -OperationTimeoutSec 5 -ErrorAction Stop)
        $acum.DiscFizicProbleme = @($dd | Where-Object { $_.Status -in 'Pred Fail', 'Error', 'Degraded', 'NonRecover' } | ForEach-Object { '{0}: {1}' -f $_.Model, $_.Status })
    }
    catch { Write-Error "stare discuri: $($_.Exception.Message)" }
    [pscustomobject]@{ Evenimente = $ev; Acum = $acum }
}

function Get-ItaColInstalari {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Semnatura comuna a colectorilor: runner-ul trimite aceiasi parametri (De, Max, Config, Detaliat) tuturor.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][datetime]$De, [int]$Max = 300, [hashtable]$Config = @{}, [switch]$Detaliat)
    [pscustomobject]@{ Evenimente = @(Get-ItaEvenimentCategorie -Categorie 'Instalari' -De $De -Max $Max -Detaliat:$Detaliat); Acum = @{} }
}

function Get-ItaColDispozitive {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Semnatura comuna a colectorilor: runner-ul trimite aceiasi parametri (De, Max, Config, Detaliat) tuturor.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][datetime]$De, [int]$Max = 300, [hashtable]$Config = @{}, [switch]$Detaliat)
    [pscustomobject]@{ Evenimente = @(Get-ItaEvenimentCategorie -Categorie 'Dispozitive' -De $De -Max $Max -Detaliat:$Detaliat); Acum = @{} }
}

function Get-ItaColCont {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Semnatura comuna a colectorilor: runner-ul trimite aceiasi parametri (De, Max, Config, Detaliat) tuturor.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][datetime]$De, [int]$Max = 300, [hashtable]$Config = @{}, [switch]$Detaliat)
    [pscustomobject]@{ Evenimente = @(Get-ItaEvenimentCategorie -Categorie 'Cont' -De $De -Max $Max -Detaliat:$Detaliat); Acum = @{} }
}

function Get-ItaColOra {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Semnatura comuna a colectorilor: runner-ul trimite aceiasi parametri (De, Max, Config, Detaliat) tuturor.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][datetime]$De, [int]$Max = 300, [hashtable]$Config = @{}, [switch]$Detaliat)
    $ev = @()
    try { $ev = @(Get-ItaEvenimentCategorie -Categorie 'Ora' -De $De -Max $Max -Detaliat:$Detaliat) } catch { Write-Error $_.Exception.Message }
    $acum = @{}
    try {
        $sursa = ([string](Invoke-ItaExe -Fisier 'w32tm.exe' -Argumente '/query /source' -TimeoutMs 3000)).Trim()
        $gazda = ($sursa -split ',')[0].Trim()
        $acum.SursaOra = $gazda
        # Doar un nume de gazda valid: "Local CMOS Clock", "Free-running System Clock", "VM IC ..." (si variantele
        # localizate, NEVERIFICAT) contin spatii si sunt respinse; un domeniu .local (DC01.spital.local) e acceptat.
        if ($gazda -match '^[A-Za-z0-9][\w.\-]*$') {
            $iesire = [string](Invoke-ItaExe -Fisier 'w32tm.exe' -Argumente "/stripchart /computer:$gazda /dataonly /samples:1" -TimeoutMs 4000)
            # Separatorul zecimal poate fi ',' pe un Windows in romana (NEVERIFICAT daca w32tm il localizeaza): acceptam ambele.
            if ($iesire -match '([+-]\d+(?:[.,]\d+)?)s') {
                $acum.DecalajOraSec = [math]::Round([double]::Parse(($matches[1] -replace ',', '.'), [Globalization.CultureInfo]::InvariantCulture), 1)
                $acum.DecalajOraAbsSec = [math]::Abs($acum.DecalajOraSec)
            }
        }
    }
    catch { Write-Error "w32tm: $($_.Exception.Message)" }
    [pscustomobject]@{ Evenimente = $ev; Acum = $acum }
}

function Get-ItaColGPO {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Semnatura comuna a colectorilor: runner-ul trimite aceiasi parametri (De, Max, Config, Detaliat) tuturor.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][datetime]$De, [int]$Max = 300, [hashtable]$Config = @{}, [switch]$Detaliat)
    [pscustomobject]@{ Evenimente = @(Get-ItaEvenimentCategorie -Categorie 'GPO' -De $De -Max $Max -Detaliat:$Detaliat); Acum = @{} }
}

function Get-ItaColSistem {
    # Doar FOTOGRAFIE ACUM: CPU, RAM, utilizator logat, top 5 procese.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Semnatura comuna a colectorilor: runner-ul trimite aceiasi parametri (De, Max, Config, Detaliat) tuturor.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][datetime]$De, [int]$Max = 300, [hashtable]$Config = @{}, [switch]$Detaliat)
    $acum = @{}
    try {
        $cpu = @(Get-CimInstance -ClassName Win32_Processor -Property LoadPercentage -OperationTimeoutSec 5 -ErrorAction Stop)
        $acum.CpuProcent = [math]::Round(($cpu | Measure-Object -Property LoadPercentage -Average).Average)
    }
    catch { Write-Error "CPU: $($_.Exception.Message)" }
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -Property FreePhysicalMemory, TotalVisibleMemorySize -OperationTimeoutSec 5 -ErrorAction Stop
        $acum.RamLiberProcent = [math]::Round(100 * $os.FreePhysicalMemory / $os.TotalVisibleMemorySize)
    }
    catch { Write-Error "RAM: $($_.Exception.Message)" }
    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -Property UserName -OperationTimeoutSec 5 -ErrorAction Stop
        $acum.Utilizator = [string]$cs.UserName
    }
    catch { Write-Error "utilizator: $($_.Exception.Message)" }
    try {
        $toate = @(Get-ItaProcesCpu)
        $top = @($toate | Sort-Object -Property @{ Expression = 'Cpu'; Descending = $true }, @{ Expression = 'RamMB'; Descending = $true } | Select-Object -First 5)
        $acum.TopProcese = @($top | ForEach-Object { '{0} {1}% {2} MB' -f $_.Nume, $_.Cpu, $_.RamMB })
        $vinovat = $top | Select-Object -First 1
        if ($vinovat -and $vinovat.Cpu -lt 20) { $vinovat = $toate | Sort-Object RamMB -Descending | Select-Object -First 1 }
        if ($vinovat) { $acum.ProcesTop = '{0} ({1}% CPU, {2} MB)' -f $vinovat.Nume, $vinovat.Cpu, $vinovat.RamMB }
    }
    catch { Write-Error "procese: $($_.Exception.Message)" }
    [pscustomobject]@{ Evenimente = @(); Acum = $acum }
}

function Get-ItaColectorLista {
    # Ordinea conteaza: cei mai lenti pornesc primii. BugetSec = timp maxim de rulare al colectorului.
    [CmdletBinding()]
    param()
    @(
        @{ Nume = 'Cont'; Functie = 'Get-ItaColCont'; BugetSec = 12 }
        @{ Nume = 'Retea'; Functie = 'Get-ItaColRetea'; BugetSec = 12 }
        @{ Nume = 'Ora'; Functie = 'Get-ItaColOra'; BugetSec = 10 }
        @{ Nume = 'Imprimare'; Functie = 'Get-ItaColImprimare'; BugetSec = 10 }
        @{ Nume = 'Sistem'; Functie = 'Get-ItaColSistem'; BugetSec = 8 }
        @{ Nume = 'Restart'; Functie = 'Get-ItaColRestart'; BugetSec = 8 }
        @{ Nume = 'Aplicatii'; Functie = 'Get-ItaColAplicatii'; BugetSec = 8 }
        @{ Nume = 'Servicii'; Functie = 'Get-ItaColServicii'; BugetSec = 8 }
        @{ Nume = 'Disc'; Functie = 'Get-ItaColDisc'; BugetSec = 8 }
        @{ Nume = 'Instalari'; Functie = 'Get-ItaColInstalari'; BugetSec = 8 }
        @{ Nume = 'Dispozitive'; Functie = 'Get-ItaColDispozitive'; BugetSec = 8 }
        @{ Nume = 'GPO'; Functie = 'Get-ItaColGPO'; BugetSec = 8 }
    )
}
