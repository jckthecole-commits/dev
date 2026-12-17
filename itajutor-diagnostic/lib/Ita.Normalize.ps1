# ITAjutor Diagnostic - transforma un EventLogRecord (sau un eveniment din fixture) in MODELUL COMUN.
# Se folosesc doar Properties (neutre ca limba), niciodata textul localizat al mesajului.
# Indexurile Properties sunt cele din manifestul providerului; cele nesigure sunt marcate NEVERIFICAT.

function Get-ItaNumeExe {
    # 'C:\Windows\system32\winlogon.exe (ATI-07)' -> 'winlogon.exe'
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][string]$Text)
    if ($Text -match '(?i)([^\\/:*?"<>|\s]+\.exe)') { return $matches[1] }
    [string]$Text
}

function Get-ItaDispozitivScurt {
    # 'USB\VID_0781&PID_5567\4C5300012311' -> 'USB\VID_0781&PID_5567' (fara seria dispozitivului)
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][string]$Id)
    $p = @($Id -split '\\')
    if ($p.Count -ge 2) { return ($p[0] + '\' + $p[1]) }
    [string]$Id
}

function Get-ItaMotivLogon {
    [CmdletBinding()]
    [OutputType([string])]
    param([string]$Stare, [string]$SubStare)
    $cod = $SubStare
    if (-not $cod -or $cod -eq '0x00000000') { $cod = $Stare }
    switch ($cod) {
        '0xC000006A' { 'parola gresita' }
        '0xC0000064' { 'utilizator inexistent' }
        '0xC0000234' { 'cont blocat' }
        '0xC0000072' { 'cont dezactivat' }
        '0xC0000071' { 'parola expirata' }
        '0xC0000193' { 'cont expirat' }
        '0xC0000070' { 'statie nepermisa' }
        '0xC000006F' { 'in afara orelor permise' }
        '0xC0000224' { 'trebuie schimbata parola' }
        '0xC000015B' { 'tip de logare nepermis' }
        '0xC000006D' { 'utilizator sau parola gresita' }
        default { "cod $cod" }
    }
}

function ConvertFrom-ItaRecord {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]$Record,
        # ServiceMap: DisplayName -> Name (din Win32_Service); Imprimante: nume imprimante instalate.
        [hashtable]$Context = @{},
        [switch]$Detaliat
    )
    process {
        $r = $Record
        $prov = [string]$r.ProviderName
        $id = [int]$r.Id
        $p = New-Object 'System.Collections.Generic.List[object]'
        foreach ($x in @($r.Properties)) { $p.Add($x.Value) }
        while ($p.Count -lt 24) { $p.Add($null) }
        $tot = (@($p | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })) -join ' | '

        $sev = 'Info'
        switch ([int]$r.Level) { 1 { $sev = 'Critical' } 2 { $sev = 'Error' } 3 { $sev = 'Warn' } }
        $cat = ''
        $sum = ''
        $f = @{}

        if ($prov -eq 'Microsoft-Windows-Kernel-Power' -and $id -eq 41) {
            # Properties: 0 BugcheckCode, 1-4 BugcheckParameter, 5 SleepInProgress, 6 PowerButtonTimestamp
            $cat = 'Restart'; $sev = 'Critical'
            $bc = ConvertTo-ItaNumar $p[0]
            $f.BugcheckCode = $bc
            $f.ButonPornire = ((ConvertTo-ItaNumar $p[6]) -ne 0)
            if ($bc -ne 0) {
                $f.BugcheckCod = '0x{0:X8}' -f $bc
                $sum = "Repornire neasteptata dupa ecran albastru (cod $($f.BugcheckCod))"
            }
            else {
                $sum = 'Repornire fara oprire curata (curent cazut sau PC blocat)'
                if ($f.ButonPornire) { $sum += '; butonul de pornire a fost tinut apasat' }
            }
        }
        elseif ($prov -eq 'EventLog') {
            $cat = 'Restart'
            switch ($id) {
                6008 { $sev = 'Error'; $sum = 'Oprirea anterioara a PC-ului a fost neasteptata' }
                6005 { $sum = 'Windows a pornit' }
                6006 { $sum = 'Windows s-a oprit curat' }
                default { $sum = "EventLog $id" }
            }
        }
        elseif ($prov -eq 'User32' -and $id -eq 1074) {
            # 0 proces, 1 PC, 2 motiv, 3 cod motiv, 4 tip oprire, 5 comentariu (NU il folosim), 6 utilizator
            $cat = 'Restart'
            $f.Proces = Get-ItaNumeExe ([string]$p[0])
            $f.Utilizator = [string]$p[6]
            $sum = "Oprire/repornire ceruta ($([string]$p[4])) de $($f.Proces), utilizator $($f.Utilizator)"
        }
        elseif ($id -eq 1001 -and ($prov -eq 'Microsoft-Windows-WER-SystemErrorReporting' -or $prov -eq 'BugCheck')) {
            $cat = 'Restart'; $sev = 'Critical'
            $f.BugcheckCod = ''
            if ([string]$p[0] -match '0x[0-9a-fA-F]+') { $f.BugcheckCod = $matches[0] }
            $sum = "Ecran albastru (BSOD), cod $($f.BugcheckCod)"
        }
        elseif ($prov -eq 'Application Error') {
            # 0 aplicatie, 3 modul, 6 cod exceptie, 10 cale aplicatie (nu o folosim)
            $cat = 'Aplicatii'; $sev = 'Error'
            $f.App = [string]$p[0]; $f.Modul = [string]$p[3]; $f.Cod = Format-ItaHex $p[6]
            # 11 = calea modulului: daca e in spool\DRIVERS, aplicatia a cazut in driverul de imprimanta.
            $f.ModulImprimanta = ([string]$p[11] -match '(?i)\\spool\\drivers\\')
            $sum = "$($f.App) a cazut (modul $($f.Modul), cod $($f.Cod))"
            if ($f.ModulImprimanta) { $sum += ' in driverul de imprimanta' }
        }
        elseif ($prov -eq 'Application Hang') {
            $cat = 'Aplicatii'; $sev = 'Error'
            $f.App = [string]$p[0]
            $sum = "$($f.App) nu a mai raspuns si a fost inchis"
        }
        elseif ($prov -eq '.NET Runtime') {
            $cat = 'Aplicatii'; $sev = 'Error'
            $f.App = ''; $f.Exceptie = ''
            if ($tot -match '(?i)([\w.\-]+\.exe)') { $f.App = $matches[1] }
            if ($tot -match '\b((?:[A-Za-z_][\w]*\.)*[A-Za-z_]\w*Exception)\b') { $f.Exceptie = $matches[1] }
            $sum = "$($f.App) (.NET) a cazut: $($f.Exceptie)"
        }
        elseif ($prov -eq 'Windows Error Reporting') {
            # 2 tip eveniment (APPCRASH, AppHangB1...), 5 P1 = aplicatia
            $cat = 'Aplicatii'; $sev = 'Info'
            $f.Tip = [string]$p[2]; $f.App = [string]$p[5]
            $sum = "Raport WER $($f.Tip): $($f.App)"
        }
        elseif ($prov -eq 'Service Control Manager') {
            # 7009: 0 = timeout ms, 1 = serviciu; restul: 0 = serviciu (nume afisat, localizat)
            $afisat = [string]$p[0]
            if ($id -eq 7009) { $afisat = [string]$p[1] }
            $nume = $afisat
            if ($Context.ServiceMap -and $Context.ServiceMap.ContainsKey($afisat)) { $nume = [string]$Context.ServiceMap[$afisat] }
            $f.Serviciu = $nume; $f.ServiciuAfisat = $afisat
            $cat = 'Servicii'; $sev = 'Error'
            # Servicii din ServiciiIgnorate (updatere, pornire la cerere): erorile lor sunt zgomot cunoscut -> Warn,
            # ca sa nu para "erori noi" dupa o instalare (REGRESIE-UPDATE) si nici erori fara tipar.
            if (@($Context.ServiciiIgnorate | Where-Object { $_ -and $nume -like $_ }).Count) { $sev = 'Warn' }
            switch ($id) {
                7031 { $sum = "Serviciul $afisat s-a oprit neasteptat (de $($p[1]) ori); Windows il reporneste" }
                7034 { $sum = "Serviciul $afisat s-a oprit neasteptat (de $($p[1]) ori)" }
                7000 { $sum = "Serviciul $afisat nu a putut porni" }
                7009 { $sum = "Serviciul $afisat nu a raspuns la pornire (timeout)" }
                7023 { $sum = "Serviciul $afisat s-a oprit cu eroare" }
                7045 { $cat = 'Instalari'; $sev = 'Info'; $f.Ce = $afisat; $sum = "Serviciu sau driver nou instalat: $afisat" }
                default { $sev = 'Warn'; $sum = "Service Control Manager $id ($afisat)" }
            }
        }
        elseif ($prov -eq 'Microsoft-Windows-PrintService') {
            # Mesajele PrintService pot contine NUME DE DOCUMENTE: folosim doar potriviri cu imprimantele cunoscute si .dll.
            $cat = 'Imprimare'
            $f.Imprimanta = ''; $f.Modul = ''
            foreach ($n in @($Context.Imprimante | Where-Object { $_ } | Sort-Object Length -Descending)) {
                if ($tot.IndexOf([string]$n, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $f.Imprimanta = [string]$n; break }
            }
            if ($tot -match '(?i)([\w\-]+\.dll)') { $f.Modul = $matches[1] }
            switch ($id) {
                808 { $sum = "Spooler-ul nu a putut incarca modulul de driver $($f.Modul)" }
                372 { $sum = 'Un document nu s-a putut tipari' }
                default { $sum = "Eroare in serviciul de imprimare (eveniment $id)" }
            }
            if ($f.Imprimanta) { $sum += " la imprimanta $($f.Imprimanta)" }
        }
        elseif ($prov -eq 'Tcpip' -and $id -eq 4199) {
            $cat = 'Retea'; $sev = 'Error'
            $txt = $tot
            if ($txt -notmatch '\d{1,3}(?:\.\d{1,3}){3}' -and $r.Message) { $txt = [string]$r.Message }
            $f.Ip = ''; $f.Mac = ''
            if ($txt -match '\b(\d{1,3}(?:\.\d{1,3}){3})\b') { $f.Ip = $matches[1] }
            if ($txt -match '(?i)\b([0-9A-F]{2}(?:[-:][0-9A-F]{2}){5})\b') { $f.Mac = $matches[1].ToUpperInvariant() }
            $sum = "Conflict de adresa IP: $($f.Ip) este folosita si de $($f.Mac)"
        }
        elseif ($prov -eq 'Microsoft-Windows-Dhcp-Client') {
            # NEVERIFICAT: ID-urile exacte (1001 fara adresa, 1003 reinnoire esuata); colectam dupa nivel.
            $cat = 'Retea'
            switch ($id) {
                1001 { $sum = 'DHCP: PC-ul nu a primit adresa IP de la server' }
                1003 { $sum = 'DHCP: adresa IP nu a putut fi reinnoita' }
                default { $sum = "DHCP: problema la obtinerea adresei IP (eveniment $id)" }
            }
        }
        elseif ($prov -eq 'Microsoft-Windows-WLAN-AutoConfig') {
            # 8003, sablon confirmat pe Windows: 0 InterfaceGuid, 1 InterfaceDescription, 4 SSID, 6 Reason.
            $cat = 'Retea'; $sev = 'Warn'
            $f.Ssid = [string]$p[4]
            $sum = "Wi-Fi deconectat ($($f.Ssid))"
        }
        elseif ($prov -eq 'Microsoft-Windows-NDIS') {
            # 10400: 0 IfGuid, 1 IfIndex, 2 IfLuid, 3 AdapterName, 4 ResetReason, 5 ResetCount
            $cat = 'Retea'; $sev = 'Warn'
            $f.Placa = [string]$p[3]
            $sum = "Placa de retea $($f.Placa) s-a resetat (driverul sau hardware-ul nu a raspuns)"
        }
        elseif ($prov -eq 'Microsoft-Windows-NetworkProfile') {
            # 10001 (retea deconectata): 0 Name, 1 Description, 2 Guid, 3 Type, 4 State, 5 Category
            $cat = 'Retea'; $sev = 'Warn'
            $f.ReteaNume = [string]$p[0]
            $sum = "Conexiunea de retea $($f.ReteaNume) s-a pierdut"
        }
        elseif ($prov -eq 'disk') {
            $cat = 'Disc'
            $f.Disc = ''
            if ($tot -match '(?i)(Harddisk\d+)') { $f.Disc = $matches[1] }
            switch ($id) {
                7 { $sev = 'Error'; $sum = "Sector defect pe disc ($($f.Disc))" }
                51 { $sev = 'Warn'; $sum = "Eroare de disc la paginare ($($f.Disc))" }
                153 { $sev = 'Warn'; $sum = 'Operatie de disc reincercata (disc lent sau defect)' }
                default { $sum = "disk $id" }
            }
        }
        elseif ($id -eq 129 -and $prov -notlike 'Microsoft-Windows-*') {
            # NEVERIFICAT: providerul lui 129 este driverul miniport (storahci, stornvme, iaStor...).
            $cat = 'Disc'; $sev = 'Warn'
            $sum = "Resetare a controlerului de disc ($prov)"
        }
        elseif ($prov -like '*Ntfs*') {
            $cat = 'Disc'
            $f.Volum = ''
            if ($tot -match '\b([A-Z]:)') { $f.Volum = $matches[1] }
            if ($id -eq 55) { $sev = 'Error'; $sum = "Sistemul de fisiere NTFS este corupt pe $($f.Volum)" }
            else { $sum = "Volumul $($f.Volum) are nevoie de verificare (chkdsk), eveniment $id" }
        }
        elseif ($prov -eq 'MsiInstaller') {
            $cat = 'Instalari'; $sev = 'Info'
            $txt = [string]$p[0]
            $prod = $txt
            if ($txt -match '^\s*[^:]{1,20}:\s*(.+?)\s+--') { $prod = $matches[1] }
            $f.Produs = $prod; $f.Ce = $prod
            if ($id -eq 11724) { $sum = "Program dezinstalat: $prod" } else { $sum = "Program instalat: $prod" }
        }
        elseif ($prov -eq 'Microsoft-Windows-WindowsUpdateClient') {
            $cat = 'Instalari'
            $titlu = [string]$p[0]
            if ($id -eq 20) { $titlu = [string]$p[1] }
            $f.Kb = ''
            if ($titlu -match '(KB\d{6,8})') { $f.Kb = $matches[1] }
            $f.Ce = $f.Kb
            if (-not $f.Ce) { $f.Ce = $titlu }
            if ($id -eq 20) { $sev = 'Error'; $sum = "Update esuat ($(Format-ItaHex $p[0])): $titlu" }
            else { $sev = 'Info'; $sum = "Update instalat: $titlu" }
        }
        elseif ($prov -eq 'Microsoft-Windows-UserPnp') {
            # 20001: 0 DriverName (calea .inf), 1 DriverVersion, 2 DriverProvider, 3 DeviceInstanceID, 8 InstallStatus, 9 DriverDescription
            $cat = 'Instalari'; $sev = 'Info'
            $f.Driver = [string]$p[0]
            if ($f.Driver -match '(?i)([\w\-]+\.inf)') { $f.Driver = $matches[1] }
            $f.Dispozitiv = Get-ItaDispozitivScurt ([string]$p[3])
            $f.Ce = $f.Driver
            if ([string]$p[9]) { $f.Ce = '{0} ({1})' -f $p[9], $f.Driver }
            $sum = "Driver instalat: $($f.Ce) pentru $($f.Dispozitiv)"
            if ((ConvertTo-ItaNumar $p[8]) -ne 0) { $sev = 'Warn'; $sum = "Instalare de driver esuata ($(Format-ItaHex $p[8])): $($f.Ce) pentru $($f.Dispozitiv)" }
        }
        elseif ($prov -eq 'Microsoft-Windows-Kernel-PnP') {
            # 400/410: 0 DeviceInstanceId, 1 DriverName (.inf)
            $cat = 'Dispozitive'; $sev = 'Info'
            $dev = [string]$p[0]
            $f.Dispozitiv = Get-ItaDispozitivScurt $dev
            $f.Driver = [string]$p[1]
            $f.Usb = ($dev -match '(?i)^(USB|USBSTOR|USBPRINT)\\' -or $dev -match '(?i)^HID\\VID_')
            if ($id -eq 400) { $sum = "Dispozitiv configurat: $($f.Dispozitiv) ($($f.Driver))" }
            else { $sum = "Dispozitiv pornit: $($f.Dispozitiv) ($($f.Driver))" }
        }
        elseif ($prov -eq 'Microsoft-Windows-Security-Auditing') {
            $cat = 'Cont'
            if ($id -eq 4624) {
                # Conturile virtuale DWM-n (S-1-5-90-...) si UMFD-n (S-1-5-96-...) apar la fiecare pornire: nu sunt oameni.
                if ([string]$p[4] -match '^S-1-5-(90|96)-') { return }
                # 4 TargetUserSid, 5 TargetUserName, 6 TargetDomainName, 8 LogonType, 18 IpAddress
                $f.Utilizator = "$($p[6])\$($p[5])"; $f.TipLogon = [int](ConvertTo-ItaNumar $p[8]); $f.Ip = [string]$p[18]
                $tip = switch ($f.TipLogon) { 2 { 'la tastatura' } 7 { 'deblocare' } 10 { 'RDP' } 11 { 'cache' } default { "tip $($f.TipLogon)" } }
                $sum = "Autentificare reusita $($f.Utilizator) ($tip)"
                if ($f.TipLogon -eq 10 -and $f.Ip -and $f.Ip -ne '-') { $sum += " de la $($f.Ip)" }
            }
            elseif ($id -eq 4625) {
                # 5 TargetUserName, 6 TargetDomainName, 7 Status, 9 SubStatus, 10 LogonType, 13 WorkstationName, 19 IpAddress
                $sev = 'Warn'
                $f.Utilizator = "$($p[6])\$($p[5])"; $f.Stare = Format-ItaHex $p[7]; $f.SubStare = Format-ItaHex $p[9]
                $f.TipLogon = [int](ConvertTo-ItaNumar $p[10]); $f.Statie = [string]$p[13]; $f.Ip = [string]$p[19]
                $f.Blocat = ($f.Stare -eq '0xC0000234' -or $f.SubStare -eq '0xC0000234')
                $sum = "Autentificare esuata $($f.Utilizator) (tip $($f.TipLogon), $(Get-ItaMotivLogon $f.Stare $f.SubStare))"
                if ($f.Ip -and $f.Ip -ne '-') { $sum += " de la $($f.Ip)" }
            }
            elseif ($id -eq 4740) {
                # 0 TargetUserName, 1 TargetDomainName = calculatorul apelant (particularitate a lui 4740)
                $sev = 'Error'
                $f.Utilizator = [string]$p[0]; $f.Sursa = [string]$p[1]; $f.Blocat = $true
                $sum = "Cont blocat: $($f.Utilizator) (sursa: $($f.Sursa))"
            }
            else { $sum = "Securitate $id" }
        }
        elseif ($prov -eq 'Microsoft-Windows-Kernel-General' -and $id -eq 1) {
            # 0 NewTime, 1 OldTime (UTC)
            $cat = 'Ora'
            $nou = ConvertTo-ItaDate $p[0]; $vechi = ConvertTo-ItaDate $p[1]
            $salt = 0.0
            if ($nou -and $vechi) { $salt = [math]::Round(($nou - $vechi).TotalMinutes, 1) }
            $f.SaltMinute = [math]::Abs($salt)
            if ($f.SaltMinute -gt 2) { $sev = 'Warn' } else { $sev = 'Info' }
            $sum = 'Ora sistemului s-a schimbat cu {0} min' -f $salt.ToString('+0.0;-0.0;0', [Globalization.CultureInfo]::InvariantCulture)
        }
        elseif ($prov -eq 'Microsoft-Windows-GroupPolicy') {
            $cat = 'GPO'
            switch ($id) {
                1129 { $sum = 'GPO: nu exista conexiune la controlerul de domeniu' }
                1055 { $sum = 'GPO: numele calculatorului nu a putut fi rezolvat (DNS/domeniu)' }
                1058 { $sum = 'GPO: fisierul de politici (gpt.ini) nu a putut fi citit' }
                1030 { $sum = 'GPO: politicile nu au putut fi obtinute' }
                1085 { $sum = 'GPO: o extensie de politici a esuat' }
                default { $sum = "GPO: eroare la aplicarea politicilor (eveniment $id)" }
            }
        }
        else {
            $cat = 'Altele'
            if ($Context.Categorie) { $cat = $Context.Categorie }
            $sum = "$prov $id"
        }

        $f.Semnatura = '{0}|{1}|{2}{3}{4}' -f $prov, $id, $f.App, $f.Serviciu, $f.Modul
        $raw = $null
        if ($Detaliat) {
            if ($cat -eq 'Imprimare') { $raw = '<mesaj omis: poate contine nume de documente>' }
            else { $raw = [string]$r.Message }
        }
        $t = ConvertTo-ItaDate $r.TimeCreated
        if ($null -eq $t) { $t = [datetime]::MinValue }
        ConvertTo-ItaEvent -Time $t -Category $cat -Severity $sev -Provider $prov -Id $id -Summary $sum -Campuri $f -Raw $raw
    }
}
