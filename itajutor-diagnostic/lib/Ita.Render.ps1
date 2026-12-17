# ITAjutor Diagnostic - renderere: Text compact (max 60 linii), Json complet, OneLine (o linie per PC, pentru flota).
# Plasa finala de siguranta: tot ce iese trece prin Protect-ItaText + ASCII.

function Get-ItaFapt {
    # Valoare din FOTOGRAFIA ACUM pentru afisare; lipsa (colector picat) -> 'n/a'.
    [CmdletBinding()]
    [OutputType([string])]
    param([hashtable]$Acum, [string]$Cheie, [string]$Gol = '-')
    if (-not $Acum.ContainsKey($Cheie) -or $null -eq $Acum[$Cheie]) { return 'n/a' }
    $v = $Acum[$Cheie]
    if ($v -is [bool]) { if ($v) { return 'DA' } else { return 'NU' } }
    if ($v -is [array]) { if (@($v).Count -eq 0) { return $Gol } else { return (@($v) -join ', ') } }
    if ([string]$v -eq '') { return $Gol }
    [string]$v
}

function Format-ItaLinie {
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyString()][string]$Text, [int]$Latime = 150)
    $t = ConvertTo-ItaAscii (Protect-ItaText $Text)
    if ($t.Length -gt $Latime) { $t = $t.Substring(0, $Latime - 3) + '...' }
    $t.TrimEnd()
}

function Split-ItaRand {
    # Imparte un text lung pe randuri (la spatii), cu prefix pe primul rand si indentare pe urmatoarele.
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowEmptyString()][string]$Text, [string]$Prefix = '', [int]$Latime = 145, [int]$MaxRanduri = 3)
    $indent = ' ' * $Prefix.Length
    $loc = [math]::Max(20, $Latime - $Prefix.Length)
    $t = ($Text -replace '\s+', ' ').Trim()
    $randuri = New-Object System.Collections.Generic.List[string]
    while ($t.Length -gt $loc -and $randuri.Count -lt $MaxRanduri - 1) {
        $i = $t.LastIndexOf(' ', $loc)
        if ($i -le 0) { $i = $loc }
        $randuri.Add($t.Substring(0, $i))
        $t = $t.Substring($i).TrimStart()
    }
    if ($t.Length -gt $loc) { $t = $t.Substring(0, $loc - 3) + '...' }
    $randuri.Add($t)
    for ($i = 0; $i -lt $randuri.Count; $i++) {
        if ($i -eq 0) { $Prefix + $randuri[$i] } else { $indent + $randuri[$i] }
    }
}

function Format-ItaText {
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)]$Raport, [switch]$Detaliat, [int]$MaxLinii = 60, [int]$Latime = 150)
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $a = $Raport.Acum
    if ($null -eq $a) { $a = @{} }
    $L = New-Object System.Collections.Generic.List[string]
    $L.Add(('ITAjutor Diagnostic {0} | PC {1} | user {2} | {3} | ultimele {4} h' -f $Raport.Versiune, $Raport.Pc, $Raport.Utilizator, $Raport.Pana.ToString('yyyy-MM-dd HH:mm', $ci), $Raport.Ore))

    $L.Add('=== VERDICT (top 3 cauze, scor 0-100) ===')
    $cauze = @($Raport.Cauze | Select-Object -First 3)
    for ($i = 0; $i -lt $cauze.Count; $i++) {
        $c = $cauze[$i]
        $L.Add(('{0}. [{1}] {2}  ({3})' -f ($i + 1), $c.Scor, $c.Verdict, $c.Regula))
        $nrDovezi = 2
        if ($i -eq 0) { $nrDovezi = 3 }
        $dov = @($c.Dovezi)
        foreach ($d in ($dov | Select-Object -First $nrDovezi)) { $L.Add("   dovada : $d") }
        if ($dov.Count -gt $nrDovezi) { $L.Add(('   dovada : (+{0} alte dovezi in raportul JSON)' -f ($dov.Count - $nrDovezi))) }
        foreach ($r in (Split-ItaRand -Text $c.Actiune -Prefix '   ACTIUNE: ' -Latime $Latime -MaxRanduri 3)) { $L.Add($r) }
    }

    $L.Add('=== FOTOGRAFIE ACUM ===')
    $gw = 'netestat'
    if ($a.FaraGateway -eq $true) { $gw = 'LIPSA (fara retea?)' }
    elseif ($null -ne $a.GatewayRaspunde) {
        if ($a.GatewayRaspunde) { $gw = 'raspunde' }
        elseif ($a.DnsRaspunde -eq $true) { $gw = 'fara raspuns la ping (DNS merge: ping blocat?)' }
        else { $gw = 'NU RASPUNDE' }
    }
    $dns = 'netestat'
    if ($null -ne $a.DnsRaspunde) { if ($a.DnsRaspunde) { $dns = 'raspunde' } else { $dns = 'NU RASPUNDE' } }
    $L.Add((' Sistem  : pornit de {0} h | restart in asteptare: {1} | CPU {2}% | RAM liber {3}%' -f (Get-ItaFapt $a 'UptimeOre'), (Get-ItaFapt $a 'RestartInAsteptare'), (Get-ItaFapt $a 'CpuProcent'), (Get-ItaFapt $a 'RamLiberProcent')))
    $L.Add((' Disc    : {0} | probleme SMART: {1}' -f (Get-ItaFapt $a 'Discuri'), (Get-ItaFapt $a 'DiscFizicProbleme' 'niciuna')))
    $L.Add((' Procese : {0}' -f (Get-ItaFapt $a 'TopProcese')))
    $L.Add((' Retea   : IP {0} | gateway {1} {2} | DNS {3} {4} | unitati: {5}' -f (Get-ItaFapt $a 'Ip'), (Get-ItaFapt $a 'Gateway'), $gw, (Get-ItaFapt $a 'Dns'), $dns, (Get-ItaFapt $a 'UnitatiRetea' 'niciuna')))
    $L.Add((' Imprim. : spooler {0} | offline: {1} | cozi blocate: {2}' -f (Get-ItaFapt $a 'Spooler'), (Get-ItaFapt $a 'ImprimanteOffline' 'niciuna'), (Get-ItaFapt $a 'CoziBlocateText' 'niciuna')))
    $ora = 'decalaj netestat (sursa: {0})' -f (Get-ItaFapt $a 'SursaOra')
    if ($null -ne $a.DecalajOraSec) { $ora = 'decalaj {0} s fata de {1}' -f (Get-ItaFapt $a 'DecalajOraSec'), (Get-ItaFapt $a 'SursaOra') }
    $L.Add((' Servicii Automatic oprite: {0} | Ora: {1}' -f (Get-ItaFapt $a 'ServiciiAutoOprite' 'niciunul'), $ora))

    # Subsol: colectori (+ timpi cu -Detaliat). Il calculam inainte, ca CRONOLOGIA sa primeasca exact liniile ramase.
    $col = @($Raport.Colectori)
    $textCol = '{0}/{1} ok' -f @($col | Where-Object { $_.Stare -eq 'ok' }).Count, $col.Count
    foreach ($g in @($col | Where-Object { $_.Stare -ne 'ok' } | Group-Object Stare)) { $textCol += ' | {0}: {1}' -f $g.Name, (@($g.Group | ForEach-Object { $_.Nume }) -join ', ') }
    # Motivul primului colector cu probleme: eroarea (indisponibil/oprit) sau primul avertisment (partial).
    $prima = @($col | Where-Object { $_.Stare -ne 'ok' -and ($_.Eroare -or @($_.Avertismente).Count) }) | Select-Object -First 1
    if ($prima) {
        $motiv = $prima.Eroare
        if (-not $motiv) { $motiv = @($prima.Avertismente)[0] }
        $textCol += ' | {0}: {1}' -f $prima.Nume, $motiv
    }
    $subsol = @(Split-ItaRand -Text $textCol -Prefix 'COLECTORI: ' -Latime $Latime -MaxRanduri 2)
    if ($Detaliat) {
        $timpi = @($col | ForEach-Object { '{0} {1}' -f $_.Nume, $_.Ms }) -join ', '
        $subsol += @(Split-ItaRand -Text ('{0} | total {1}' -f $timpi, $Raport.DurataMs) -Prefix 'TIMPI (ms): ' -Latime $Latime -MaxRanduri 2)
    }

    $ev = @($Raport.Evenimente)
    $loc = $MaxLinii - $L.Count - 1 - $subsol.Count
    $alese = @($ev | Sort-Object -Property @{ Expression = { Get-ItaRangSeveritate $_.Severity }; Descending = $true }, @{ Expression = 'Last'; Descending = $true }, Provider, Id, Summary | Select-Object -First ([math]::Max(0, $loc)) | Sort-Object First, Provider, Id, Summary)
    $total = ($ev | Measure-Object -Property Count -Sum).Sum
    if (-not $total) { $total = 0 }
    $antet = '=== CRONOLOGIE (ultimele {0} h: {1} tipuri, {2} evenimente' -f $Raport.Ore, $ev.Count, $total
    if ($alese.Count -lt $ev.Count) { $antet += "; afisate cele mai grave $($alese.Count)" }
    $L.Add($antet + ') ===')
    $sev = @{ Critical = 'CRIT'; Error = 'EROR'; Warn = 'AVRT'; Info = 'INFO' }
    foreach ($e in $alese) {
        $ora = Format-ItaOra $e.First $Raport.Pana
        if ($e.Count -gt 1) { $u = Format-ItaOra $e.Last $Raport.Pana; if ($u -ne $ora) { $ora = '{0}-{1}' -f $ora, $u } }
        $x = ''
        if ($e.Count -gt 1) { $x = " x$($e.Count)" }
        $L.Add((' {0,-11} {1} {2,-11} {3} {4}{5}: {6}' -f $ora, $sev[$e.Severity], $e.Category, ($e.Provider -replace '^Microsoft-Windows-', ''), $e.Id, $x, $e.Summary))
    }
    if ($ev.Count -eq 0) { $L.Add(' (niciun eveniment colectat in fereastra)') }
    foreach ($s in $subsol) { $L.Add($s) }
    @($L | Select-Object -First $MaxLinii | ForEach-Object { Format-ItaLinie -Text $_ -Latime $Latime })
}

function Format-ItaJson {
    # Raportul complet (inclusiv Raw cu -Detaliat), cu date ISO si valori redactate. ASCII.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)]$Raport, [switch]$Compact)
    ConvertTo-Json -InputObject (Protect-ItaValoare $Raport) -Depth 8 -Compress:$Compact
}

function Format-ItaOneLine {
    # ITAJUTOR | PC | user | scor | verdict | actiune | regula | ora | cheie   (primele 5 campuri cerute + 3 pentru flota)
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)]$Raport)
    $c = @($Raport.Cauze)[0]
    $ora = ''
    if ($c.Ora) { $ora = $c.Ora.ToString('yyyy-MM-ddTHH:mm', [Globalization.CultureInfo]::InvariantCulture) }
    $v = [string]$c.Verdict
    if ($v.Length -gt 140) { $v = $v.Substring(0, 137) + '...' }
    $act = [string]$c.Actiune
    if ($act.Length -gt 160) { $act = $act.Substring(0, 157) + '...' }
    $campuri = foreach ($x in @('ITAJUTOR', $Raport.Pc, $Raport.Utilizator, $c.Scor, $v, $act, $c.Regula, $ora, $c.Cheie)) {
        $t = (ConvertTo-ItaAscii (Protect-ItaText (([string]$x) -replace '[|\r\n]+', '/'))).Trim()
        if (-not $t) { $t = '-' }
        $t
    }
    $campuri -join ' | '
}
