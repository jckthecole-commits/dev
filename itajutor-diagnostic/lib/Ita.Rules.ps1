# ITAjutor Diagnostic - motorul de reguli. Regulile sunt DATE (rules\ItaReguli.psd1); aici e doar interpretorul.
#
# Clauze (toate clauzele unei reguli trebuie sa fie adevarate):
#   @{ Evenimente = <filtru>; Minim = 3; GrupPe = 'App'; InMinute = 30 }       numar / grupare / rafala
#   @{ Evenimente = <A>; Cu = <B>; InainteMinute = 2; Lipsa = $true }           corelare: B in [A-2min, A) (Lipsa = B nu exista)
#   @{ Evenimente = <A>; Cu = <B>; DupaMinute = 60; DoarNoi = $true }           corelare: B in (A, A+60min], doar erori noi
#   @{ Acum = 'DiscSistemLiberProcent'; Sub = 10; Text = '...' }                fapt din FOTOGRAFIA ACUM (Sub/Peste/Egal)
#   @{ Oricare = @( <clauza>, <clauza> ) }                                      SAU
# Filtru: @{ Categorie; Provider; Id; Severitate; Campuri = @{ Camp = valoare | @(valori) | @{ Peste; Sub; Nu } } }

function Import-ItaReguli {
    # Incarca si valideaza fisierul de reguli; o greseala de scriere e raportata clar, cu Id-ul regulii.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Cale)
    $d = Import-PowerShellDataFile -Path $Cale
    $err = New-Object System.Collections.Generic.List[string]
    foreach ($k in 'NimicGasit', 'FaraTipar', 'DateIncomplete', 'Reguli') { if (-not $d.ContainsKey($k)) { $err.Add("lipseste cheia $k") } }
    $chei = @{
        Clauza  = @('Evenimente', 'Cu', 'InainteMinute', 'DupaMinute', 'Lipsa', 'DoarNoi', 'Minim', 'GrupPe', 'InMinute', 'Acum', 'Peste', 'Sub', 'Egal', 'Text', 'Oricare')
        Filtru  = @('Categorie', 'Provider', 'Id', 'Severitate', 'Campuri')
        Regula  = @('Id', 'Scor', 'Conditii', 'Verdict', 'Actiune', 'Script', 'Cheie', 'FlotaIndiciu')
    }
    $verifClauza = $null
    $verifClauza = {
        param($c, $unde)
        if ($c -isnot [hashtable]) { $err.Add("${unde}: clauza nu e hashtable"); return }
        foreach ($k in $c.Keys) { if ($chei.Clauza -notcontains $k) { $err.Add("${unde}: cheie necunoscuta '$k'") } }
        $tipuri = @('Evenimente', 'Acum', 'Oricare' | Where-Object { $c.ContainsKey($_) })
        if ($tipuri.Count -ne 1) { $err.Add("${unde}: clauza trebuie sa aiba exact una din Evenimente/Acum/Oricare") }
        foreach ($f in 'Evenimente', 'Cu') {
            if ($c.ContainsKey($f)) { foreach ($k in $c[$f].Keys) { if ($chei.Filtru -notcontains $k) { $err.Add("${unde}: filtru $f cu cheie necunoscuta '$k'") } } }
        }
        if ($c.ContainsKey('Cu') -and -not ($c.ContainsKey('InainteMinute') -xor $c.ContainsKey('DupaMinute'))) { $err.Add("${unde}: Cu cere exact una din InainteMinute/DupaMinute") }
        if ($c.ContainsKey('Oricare')) { foreach ($s in @($c.Oricare)) { & $verifClauza $s "$unde/Oricare" } }
    }
    $ids = @{}
    foreach ($r in @($d.Reguli)) {
        $unde = "regula $($r.Id)"
        foreach ($k in $r.Keys) { if ($chei.Regula -notcontains $k) { $err.Add("${unde}: cheie necunoscuta '$k'") } }
        foreach ($k in 'Id', 'Scor', 'Conditii', 'Verdict', 'Actiune') { if (-not $r.ContainsKey($k)) { $err.Add("${unde}: lipseste $k") } }
        if ($ids.ContainsKey([string]$r.Id)) { $err.Add("${unde}: Id duplicat") }
        $ids[[string]$r.Id] = $true
        if ($r.Scor -isnot [int] -or $r.Scor -lt 0 -or $r.Scor -gt 100) { $err.Add("${unde}: Scor trebuie intre 0 si 100") }
        if (@($r.Conditii).Count -eq 0) { $err.Add("${unde}: Conditii goale") }
        foreach ($c in @($r.Conditii)) { & $verifClauza $c $unde }
    }
    if ($err.Count -gt 0) { throw ("Fisier de reguli invalid ({0}):`n - {1}" -f $Cale, ($err -join "`n - ")) }
    $d
}

function Test-ItaValoare {
    # Spec: scalar (egalitate, accepta wildcard *), lista (oricare), $true/$false, sau @{ Peste; Sub; Nu }.
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()]$Valoare, [AllowNull()]$Spec)
    if ($Spec -is [hashtable]) {
        $n = [double](ConvertTo-ItaNumar $Valoare)
        if ($Spec.ContainsKey('Peste') -and -not ($n -gt [double]$Spec.Peste)) { return $false }
        if ($Spec.ContainsKey('Sub') -and -not ($n -lt [double]$Spec.Sub)) { return $false }
        if ($Spec.ContainsKey('Nu') -and (Test-ItaValoare -Valoare $Valoare -Spec $Spec.Nu)) { return $false }
        return $true
    }
    foreach ($s in @($Spec)) {
        if ($s -is [bool]) { if ([bool]$Valoare -eq $s) { return $true } else { continue } }
        if ([string]$Valoare -like [string]$s) { return $true }
    }
    $false
}

function Test-ItaFiltru {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)]$Eveniment, [Parameter(Mandatory)][hashtable]$Filtru)
    foreach ($k in $Filtru.Keys) {
        switch ($k) {
            'Categorie' { if (-not (Test-ItaValoare $Eveniment.Category $Filtru[$k])) { return $false } }
            'Provider' { if (-not (Test-ItaValoare $Eveniment.Provider $Filtru[$k])) { return $false } }
            'Id' { if (-not (Test-ItaValoare $Eveniment.Id $Filtru[$k])) { return $false } }
            'Severitate' { if (-not (Test-ItaValoare $Eveniment.Severity $Filtru[$k])) { return $false } }
            'Campuri' {
                foreach ($c in $Filtru.Campuri.Keys) { if (-not (Test-ItaValoare $Eveniment.Campuri[$c] $Filtru.Campuri[$c])) { return $false } }
            }
        }
    }
    $true
}

function Get-ItaMaxInFereastra {
    # Cel mai mare numar de evenimente intr-o fereastra glisanta de $Minute (0 = toata perioada).
    [CmdletBinding()]
    [OutputType([int])]
    param([AllowEmptyCollection()][object[]]$Evenimente = @(), [double]$Minute = 0)
    $ev = @($Evenimente | Sort-Object Time, Provider, Id, Summary)
    if ($Minute -le 0) { return $ev.Count }
    $max = 0
    $j = 0
    for ($i = 0; $i -lt $ev.Count; $i++) {
        while (($ev[$i].Time - $ev[$j].Time).TotalMinutes -gt $Minute) { $j++ }
        if (($i - $j + 1) -gt $max) { $max = $i - $j + 1 }
    }
    $max
}

function Test-ItaClauza {
    # Intoarce @{ Ok; Dovezi (evenimente); Text (dovezi ACUM); Grup; Numar }.
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Clauza, [AllowEmptyCollection()][object[]]$Evenimente = @(), [hashtable]$Acum = @{})
    $nu = @{ Ok = $false }
    if ($Clauza.ContainsKey('Oricare')) {
        $rez = @{ Ok = $false; Dovezi = @(); Text = @(); Grup = ''; Numar = 0 }
        foreach ($s in @($Clauza.Oricare)) {
            $r = Test-ItaClauza -Clauza $s -Evenimente $Evenimente -Acum $Acum
            if (-not $r.Ok) { continue }
            $rez.Ok = $true
            $rez.Dovezi += @($r.Dovezi); $rez.Text += @($r.Text)
            if (-not $rez.Grup) { $rez.Grup = $r.Grup }
            if (-not $rez.Numar) { $rez.Numar = $r.Numar }
        }
        return $rez
    }
    if ($Clauza.ContainsKey('Acum')) {
        $cheie = [string]$Clauza.Acum
        if (-not $Acum.ContainsKey($cheie) -or $null -eq $Acum[$cheie]) { return $nu }
        $v = $Acum[$cheie]
        $n = $v
        if ($v -is [array]) { $n = @($v).Count }
        if ($Clauza.ContainsKey('Peste') -and -not ([double]$n -gt [double]$Clauza.Peste)) { return $nu }
        if ($Clauza.ContainsKey('Sub') -and -not ([double]$n -lt [double]$Clauza.Sub)) { return $nu }
        if ($Clauza.ContainsKey('Egal') -and -not ($v -eq $Clauza.Egal)) { return $nu }
        $t = "$cheie = $(@($v) -join ', ')"
        if ($Clauza.Text) { $t = Format-ItaSablon -Text $Clauza.Text -Valori $Acum }
        return @{ Ok = $true; Dovezi = @(); Text = @("ACUM: $t"); Grup = ''; Numar = 1 }
    }
    $a = @($Evenimente | Where-Object { Test-ItaFiltru -Eveniment $_ -Filtru $Clauza.Evenimente })
    $dovB = @()
    if ($Clauza.ContainsKey('Cu')) {
        $b = @($Evenimente | Where-Object { Test-ItaFiltru -Eveniment $_ -Filtru $Clauza.Cu })
        $pastrate = @()
        foreach ($x in $a) {
            if ($Clauza.ContainsKey('InainteMinute')) {
                $lo = $x.Time.AddMinutes(-[double]$Clauza.InainteMinute)
                $gasite = @($b | Where-Object { $_.Time -ge $lo -and $_.Time -lt $x.Time })
            }
            else {
                $hi = $x.Time.AddMinutes([double]$Clauza.DupaMinute)
                $gasite = @($b | Where-Object { $_.Time -gt $x.Time -and $_.Time -le $hi })
            }
            if ($Clauza.DoarNoi) {
                $vazute = @{}
                foreach ($e in $Evenimente) { if ($e.Time -lt $x.Time) { $vazute[[string]$e.Campuri.Semnatura] = $true } }
                $gasite = @($gasite | Where-Object { -not $vazute.ContainsKey([string]$_.Campuri.Semnatura) })
            }
            if ($Clauza.Lipsa) { if ($gasite.Count -eq 0) { $pastrate += $x } }
            elseif ($gasite.Count -gt 0) { $pastrate += $x; $dovB += $gasite }
        }
        $a = $pastrate
    }
    $minim = 1
    if ($Clauza.Minim) { $minim = [int]$Clauza.Minim }
    $fereastra = 0
    if ($Clauza.InMinute) { $fereastra = [double]$Clauza.InMinute }
    $grup = ''
    if ($Clauza.GrupPe) {
        $camp = [string]$Clauza.GrupPe
        $grupe = @($a | Group-Object { [string]$_.Campuri[$camp] } | Where-Object { $_.Name -and (Get-ItaMaxInFereastra -Evenimente $_.Group -Minute $fereastra) -ge $minim } | Sort-Object -Property @{ Expression = 'Count'; Descending = $true }, @{ Expression = 'Name'; Descending = $false })
        if ($grupe.Count -eq 0) { return $nu }
        $sel = @($grupe[0].Group)
        $grup = $grupe[0].Name
    }
    else {
        if ((Get-ItaMaxInFereastra -Evenimente $a -Minute $fereastra) -lt $minim) { return $nu }
        $sel = $a
    }
    @{ Ok = $true; Dovezi = @($sel) + @($dovB); Text = @(); Grup = $grup; Numar = $sel.Count }
}

function Format-ItaSablon {
    # '{App} a cazut de {Numar} ori' -> valori din dovezi / FOTOGRAFIA ACUM. Cheie lipsa -> '?'.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Valori', Justification = 'Folosit in MatchEvaluator (closure), invizibil pentru analizor.')]
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyString()][string]$Text, [hashtable]$Valori = @{})
    if (-not $Text) { return '' }
    $eval = {
        param($m)
        $k = $m.Groups[1].Value
        if (-not $Valori.ContainsKey($k) -or $null -eq $Valori[$k] -or [string]$Valori[$k] -eq '') { return '?' }
        $v = $Valori[$k]
        if ($v -is [array]) { return ((@($v) | Select-Object -First 3) -join ', ') }
        [string]$v
    }.GetNewClosure()
    [regex]::Replace($Text, '\{(\w+)\}', [Text.RegularExpressions.MatchEvaluator]$eval)
}

function Format-ItaOra {
    [CmdletBinding()]
    [OutputType([string])]
    param([datetime]$Ora, [datetime]$Referinta)
    $ci = [Globalization.CultureInfo]::InvariantCulture
    if ($Ora.Date -eq $Referinta.Date) { return $Ora.ToString('HH:mm', $ci) }
    $Ora.ToString('MM-dd HH:mm', $ci)
}

function Format-ItaDovada {
    # Evenimente de dovada -> linii scurte "09:12 Kernel-Power 41: ..." (repetitiile comasate "x40"), cronologic.
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Evenimente = @(), [datetime]$Referinta = (Get-Date))
    foreach ($e in @(Merge-ItaEveniment -Evenimente $Evenimente | Sort-Object First, Provider, Id, Summary)) {
        $ora = Format-ItaOra $e.First $Referinta
        if ($e.Count -gt 1) { $u = Format-ItaOra $e.Last $Referinta; if ($u -ne $ora) { $ora = '{0}-{1}' -f $ora, $u } }
        $x = ''
        if ($e.Count -gt 1) { $x = " x$($e.Count)" }
        '{0} {1} {2}{3}: {4}' -f $ora, ($e.Provider -replace '^Microsoft-Windows-', ''), $e.Id, $x, $e.Summary
    }
}

function Invoke-ItaReguli {
    # Evalueaza toate regulile; intoarce cauzele sortate dupa scor (apoi cele mai recente).
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][object[]]$Evenimente = @(),
        [hashtable]$Acum = @{},
        [Parameter(Mandatory)][hashtable]$Reguli,
        [Parameter(Mandatory)][datetime]$De,
        [Parameter(Mandatory)][datetime]$Pana
    )
    $ev = @($Evenimente | Where-Object { $_.Time -ge $De -and $_.Time -le $Pana } | Sort-Object Time, Provider, Id, Summary)
    $cauze = foreach ($r in @($Reguli.Reguli)) {
        $dovezi = New-Object System.Collections.Generic.List[object]
        $text = @()
        $grup = ''
        $numar = 0
        $ok = $true
        foreach ($c in @($r.Conditii)) {
            $rez = Test-ItaClauza -Clauza $c -Evenimente $ev -Acum $Acum
            if (-not $rez.Ok) { $ok = $false; break }
            foreach ($d in @($rez.Dovezi)) { if (-not $dovezi.Contains($d)) { $dovezi.Add($d) } }
            $text += @($rez.Text)
            if (-not $grup) { $grup = $rez.Grup }
            if (-not $numar) { $numar = $rez.Numar }
        }
        if (-not $ok) { continue }
        $sortate = @($dovezi | Sort-Object Time, Provider, Id, Summary)
        # Valori pentru sabloane: intai campurile dovezilor (in ordinea clauzelor), apoi faptele ACUM.
        $valori = @{}
        foreach ($d in $dovezi) {
            foreach ($k in $d.Campuri.Keys) { if (-not $valori.ContainsKey($k) -or [string]$valori[$k] -eq '') { $valori[$k] = $d.Campuri[$k] } }
        }
        foreach ($k in $Acum.Keys) { if (-not $valori.ContainsKey($k)) { $valori[$k] = $Acum[$k] } }
        $valori.Grup = $grup
        $valori.Numar = $numar
        $ora = $null
        if ($sortate.Count -gt 0) { $ora = $sortate[0].Time; $valori.Ora = Format-ItaOra $ora $Pana }
        # Cheia grupeaza PC-urile in Analyze-Fleet: o valoare necunoscuta ('?') nu trebuie sa lege PC-uri intre ele.
        $cheie = Format-ItaSablon -Text ([string]$r.Cheie) -Valori $valori
        if ($cheie -eq '?') { $cheie = '' }
        [pscustomobject]@{
            Regula  = [string]$r.Id
            Scor    = [int]$r.Scor
            Verdict = ConvertTo-ItaAscii (Protect-ItaText (Format-ItaSablon -Text $r.Verdict -Valori $valori))
            Actiune = ConvertTo-ItaAscii (Protect-ItaText (Format-ItaSablon -Text $r.Actiune -Valori $valori))
            Script  = [string]$r.Script
            Cheie   = ConvertTo-ItaAscii (Protect-ItaText $cheie)
            Ora     = $ora
            Dovezi  = @(@(Format-ItaDovada -Evenimente $sortate -Referinta $Pana) + $text)
        }
    }
    $cauze = @($cauze | Sort-Object -Property @{ Expression = 'Scor'; Descending = $true }, @{ Expression = { if ($_.Ora) { $_.Ora } else { [datetime]::MinValue } }; Descending = $true }, @{ Expression = 'Regula'; Descending = $false })
    if ($cauze.Count -gt 0) { return $cauze }
    # Nicio regula: fie chiar nimic anormal, fie erori fara tipar cunoscut (le aratam, nu ascundem).
    $erori = @($ev | Where-Object { $_.Severity -in 'Error', 'Critical' })
    $baza = $Reguli.NimicGasit
    $dov = @('Nicio eroare sau oprire anormala in fereastra analizata')
    if ($erori.Count -gt 0) { $baza = $Reguli.FaraTipar; $dov = @(Format-ItaDovada -Evenimente $erori -Referinta $Pana) }
    $val = @{ Numar = $erori.Count }
    [pscustomobject]@{
        Regula  = [string]$baza.Regula
        Scor    = [int]$baza.Scor
        Verdict = Format-ItaSablon -Text $baza.Verdict -Valori $val
        Actiune = Format-ItaSablon -Text $baza.Actiune -Valori $val
        Script  = ''
        Cheie   = ''
        Ora     = $null
        Dovezi  = $dov
    }
}
