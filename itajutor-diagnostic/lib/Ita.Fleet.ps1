# ITAjutor Diagnostic - analiza de flota: iesirile OneLine/Json de pe mai multe PC-uri -> tipare comune.

function ConvertFrom-ItaFlota {
    # Text lipit din MeshCentral (OneLine + Json + zgomot) -> o inregistrare per PC (ultima aparitie castiga; Json bate OneLine).
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Linii = @())
    $pcs = [ordered]@{}
    $citite = @{ OneLine = 0; Json = 0; Invalide = 0 }
    $normal = { param($x) $v = ([string]$x).Trim(); if ($v -eq '-' -or $v -eq '?') { '' } else { $v } }
    foreach ($l in $Linii) {
        $m = [regex]::Match([string]$l, '(?:^|\s)ITAJUTOR \| (.+)$')
        if (-not $m.Success) { continue }
        $p = @($m.Groups[1].Value -split ' \| ')
        if ($p.Count -lt 5 -or -not (& $normal $p[0])) { $citite.Invalide++; continue }
        $regula = ''
        if ($p.Count -ge 6) { $regula = & $normal $p[5] }
        $ora = $null
        if ($p.Count -ge 7 -and (& $normal $p[6])) { $ora = ConvertTo-ItaDate (& $normal $p[6]) }
        $cheie = ''
        if ($p.Count -ge 8) { $cheie = & $normal $p[7] }
        $c = [pscustomobject]@{ Regula = $regula; Scor = [int](ConvertTo-ItaNumar $p[2]); Verdict = $p[3].Trim(); Actiune = $p[4].Trim(); Ora = $ora; Cheie = $cheie }
        $pcs[$p[0].Trim()] = [pscustomobject]@{ Pc = $p[0].Trim(); Utilizator = (& $normal $p[1]); Scor = $c.Scor; Cauze = @($c); Sursa = 'OneLine' }
        $citite.OneLine++
    }
    # Documente JSON (compacte sau indentate): acolade echilibrate, sarind peste siruri.
    $rx = '\{(?=\s*"Instrument"\s*:\s*"ITAjutor Diagnostic")(?>[^{}"]+|"(?:[^"\\]|\\.)*"|(?<o>\{)|(?<-o>\}))*(?(o)(?!))\}'
    foreach ($m in [regex]::Matches(($Linii -join "`n"), $rx)) {
        try { $o = $m.Value | ConvertFrom-Json -ErrorAction Stop }
        catch { $citite.Invalide++; continue }
        $cauze = @(foreach ($c in @($o.Cauze)) {
                [pscustomobject]@{ Regula = [string]$c.Regula; Scor = [int]$c.Scor; Verdict = [string]$c.Verdict; Actiune = [string]$c.Actiune; Ora = ConvertTo-ItaDate $c.Ora; Cheie = (& $normal $c.Cheie) }
            })
        $pcs[[string]$o.Pc] = [pscustomobject]@{ Pc = [string]$o.Pc; Utilizator = (& $normal $o.Utilizator); Scor = [int]$o.Scor; Cauze = $cauze; Sursa = 'Json' }
        $citite.Json++
    }
    [pscustomobject]@{ Pc = @($pcs.Values); Citite = $citite }
}

function Get-ItaIndiciuFlota {
    # Indiciile de flota vin din reguli (FlotaIndiciu), ca sa nu fie duplicate in cod.
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][hashtable]$Reguli)
    $h = @{}
    foreach ($r in @($Reguli.Reguli)) { if ($r.FlotaIndiciu) { $h[[string]$r.Id] = [string]$r.FlotaIndiciu } }
    $h
}

function Get-ItaSectie {
    # Sectia = prefixul numelui PC-ului (ATI-07 -> ATI, CARDIO-PC12 -> CARDIO-PC). Regex configurabil, grupul 's'.
    [CmdletBinding()]
    [OutputType([string])]
    param([string]$Pc, [string]$Regex = '^(?<s>.+?)[-_]?\d+$')
    $m = [regex]::Match($Pc, $Regex)
    if ($m.Success -and $m.Groups['s'].Success -and $m.Groups['s'].Value) { return $m.Groups['s'].Value.ToUpperInvariant() }
    $Pc.ToUpperInvariant()
}

function Format-ItaInterval {
    [CmdletBinding()]
    [OutputType([string])]
    param([datetime]$De, [datetime]$Pana)
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $s = $De.ToString('yyyy-MM-dd HH:mm', $ci)
    if ($Pana.Date -eq $De.Date) { return $s + '-' + $Pana.ToString('HH:mm', $ci) }
    $s + ' - ' + $Pana.ToString('yyyy-MM-dd HH:mm', $ci)
}

function Get-ItaGrupareTimp {
    # Cel mai mare grup de cazuri (numarat in PC-uri distincte) cu ora in aceeasi fereastra de $Minute.
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Cazuri = @(), [int]$Minute = 30)
    $cu = @($Cazuri | Where-Object { $_.Ora } | Sort-Object Ora)
    $best = $null
    for ($i = 0; $i -lt $cu.Count; $i++) {
        $start = $cu[$i].Ora
        $grup = @($cu | Where-Object { $_.Ora -ge $start -and ($_.Ora - $start).TotalMinutes -le $Minute })
        $pcs = @($grup | Select-Object -ExpandProperty Pc -Unique)
        if (-not $best -or $pcs.Count -gt $best.Numar) { $best = [pscustomobject]@{ Numar = $pcs.Count; De = $grup[0].Ora; Pana = $grup[-1].Ora; Pc = $pcs; Cazuri = $grup } }
    }
    $best
}

function Get-ItaFlotaTipar {
    # Tipare: aceeasi cauza (regula + cheie) pe >= MinimPc PC-uri; aceeasi imprimanta/partajare sau acelasi server
    # prin reguli diferite; un val de probleme diferite in acelasi interval; cazuri izolate; sumar pe sectii.
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][object[]]$Pc = @(),
        [int]$FereastraMinute = 30,
        [int]$MinimPc = 2,
        [string]$SectieRegex = '^(?<s>.+?)[-_]?\d+$',
        [hashtable]$Indicii = @{}
    )
    $faraCauza = @('NIMIC-ANORMAL', 'FARA-TIPAR', 'EROARE', '')
    $cazuri = @(foreach ($p in $Pc) {
            foreach ($c in @($p.Cauze)) {
                if ($faraCauza -contains $c.Regula -or $c.Scor -le 0) { continue }
                $srv = ''
                if ($c.Cheie -match '(?:^|[\s,])\\\\([^\\\s,]+)') { $srv = $matches[1].ToLowerInvariant() }
                [pscustomobject]@{ Pc = $p.Pc; Sectie = (Get-ItaSectie -Pc $p.Pc -Regex $SectieRegex); Regula = $c.Regula; Cheie = $c.Cheie; Server = $srv; Ora = $c.Ora; Scor = $c.Scor; Verdict = $c.Verdict; Actiune = $c.Actiune }
            }
        })
    $totalSectie = @{}
    foreach ($p in $Pc) { $s = Get-ItaSectie -Pc $p.Pc -Regex $SectieRegex; $totalSectie[$s] = 1 + [int]$totalSectie[$s] }
    $sectiiText = {
        param($Grup)
        $t = @($Grup | Group-Object Sectie | Sort-Object -Property @{ Expression = 'Count'; Descending = $true }, @{ Expression = 'Name'; Descending = $false } | ForEach-Object { '{0} {1}/{2}' -f $_.Name, @($_.Group | Select-Object -ExpandProperty Pc -Unique).Count, $totalSectie[$_.Name] })
        'sectii: ' + ($t -join ', ')
    }
    $tipare = New-Object System.Collections.Generic.List[object]
    $acoperite = @{}
    $adauga = {
        param($Tip, $Titlu, $Grup, $Detalii, $Indiciu, $Actiune)
        $lista = @($Grup | Select-Object -ExpandProperty Pc -Unique)
        foreach ($x in $Grup) { $acoperite["$($x.Pc)|$($x.Regula)"] = $true }
        $tipare.Add([pscustomobject]@{ Tip = $Tip; NrPc = $lista.Count; Titlu = $Titlu; Detalii = (@($Detalii | Where-Object { $_ }) -join ' | '); Pc = $lista; Indiciu = [string]$Indiciu; Actiune = [string]$Actiune })
    }

    # 1. Aceeasi cauza pe mai multe PC-uri (+ grupare in timp, sectii).
    foreach ($g in @($cazuri | Group-Object Regula, Cheie)) {
        if (@($g.Group | Select-Object -ExpandProperty Pc -Unique).Count -lt $MinimPc) { continue }
        $prim = $g.Group[0]
        $titlu = $prim.Regula
        if ($prim.Cheie) { $titlu += " $($prim.Cheie)" }
        $timp = ''
        $t = Get-ItaGrupareTimp -Cazuri $g.Group -Minute $FereastraMinute
        if ($t -and $t.Numar -ge $MinimPc) { $timp = 'grupate in timp: {0} PC in {1}' -f $t.Numar, (Format-ItaInterval $t.De $t.Pana) }
        & $adauga 'Cauza' $titlu $g.Group @($timp, (& $sectiiText $g.Group)) $Indicii[$prim.Regula] $prim.Actiune
    }
    # 2. Aceeasi imprimanta/partajare (\\server\nume) prin reguli diferite (aceeasi regula = deja tiparul 1).
    foreach ($g in @($cazuri | Where-Object { $_.Server } | Group-Object Cheie)) {
        $reguli = @($g.Group | Select-Object -ExpandProperty Regula -Unique)
        if (@($g.Group | Select-Object -ExpandProperty Pc -Unique).Count -lt $MinimPc -or $reguli.Count -lt 2) { continue }
        & $adauga 'Resursa' "Aceeasi resursa $($g.Name)" $g.Group @(($reguli -join ', '), (& $sectiiText $g.Group)) 'mai multe PC-uri au probleme diferite cu aceeasi imprimanta/partajare: problema e la ea, nu la PC-uri' ''
    }
    # 3. Acelasi server, resurse diferite.
    foreach ($g in @($cazuri | Where-Object { $_.Server } | Group-Object Server)) {
        $chei = @($g.Group | Select-Object -ExpandProperty Cheie -Unique)
        if (@($g.Group | Select-Object -ExpandProperty Pc -Unique).Count -lt $MinimPc -or $chei.Count -lt 2) { continue }
        $reg = @($g.Group | Group-Object Regula | Sort-Object Name | ForEach-Object { '{0} x{1}' -f $_.Name, $_.Count }) -join ', '
        & $adauga 'Server' "Acelasi server \\$($g.Name)" $g.Group @($reg, ('resurse: ' + ($chei -join ', '))) 'probleme cu mai multe resurse de pe acelasi server: verifica serverul (spooler/partajari/retea)' ''
    }
    # 4. Val de probleme DIFERITE in acelasi interval (curent, retea, server comun?).
    $t = Get-ItaGrupareTimp -Cazuri $cazuri -Minute $FereastraMinute
    if ($t -and $t.Numar -ge [Math]::Max(3, $MinimPc) -and @($t.Cazuri | Select-Object -ExpandProperty Regula -Unique).Count -ge 2) {
        $reg = @($t.Cazuri | Group-Object Regula | Sort-Object -Property @{ Expression = 'Count'; Descending = $true }, @{ Expression = 'Name'; Descending = $false } | ForEach-Object { '{0} x{1}' -f $_.Name, $_.Count }) -join ', '
        & $adauga 'Timp' "Val de probleme in $(Format-ItaInterval $t.De $t.Pana)" $t.Cazuri @($reg, (& $sectiiText $t.Cazuri)) 'probleme diferite pe mai multe PC-uri in acelasi interval: cauta un eveniment comun (curent, retea, server, actualizare)' ''
    }

    $izolate = @($cazuri | Where-Object { -not $acoperite.ContainsKey("$($_.Pc)|$($_.Regula)") } | Sort-Object -Property @{ Expression = 'Scor'; Descending = $true }, Pc, Regula)
    $sectii = @($Pc | Group-Object { Get-ItaSectie -Pc $_.Pc -Regex $SectieRegex } | Sort-Object Name | ForEach-Object {
            $nume = $_.Name
            $ale = @($cazuri | Where-Object { $_.Sectie -eq $nume })
            $top = @($ale | Group-Object Regula | Sort-Object -Property @{ Expression = 'Count'; Descending = $true }, @{ Expression = 'Name'; Descending = $false } | Select-Object -First 3 | ForEach-Object { '{0} x{1}' -f $_.Name, $_.Count }) -join ', '
            [pscustomobject]@{ Sectie = $nume; Total = $_.Count; CuCauza = @($ale | Select-Object -ExpandProperty Pc -Unique).Count; Top = $top }
        })
    [pscustomobject]@{
        Tipare  = @($tipare | Sort-Object -Property @{ Expression = 'NrPc'; Descending = $true }, @{ Expression = 'Titlu'; Descending = $false })
        Izolate = $izolate
        Sectii  = $sectii
    }
}

function Format-ItaFlota {
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)]$Citire, [Parameter(Mandatory)]$Analiza, [int]$Latime = 200)
    $pcs = @($Citire.Pc)
    $erori = @($pcs | Where-Object { @($_.Cauze)[0].Regula -eq 'EROARE' })
    $cuCauza = 0
    foreach ($s in $Analiza.Sectii) { $cuCauza += $s.CuCauza }
    $L = New-Object System.Collections.Generic.List[string]
    $L.Add(('ITAjutor Analiza flota | {0} PC-uri ({1} OneLine, {2} Json) | {3} cu cauza identificata | {4} fara cauza (nimic anormal / fara tipar) | {5} cu eroare ITAjutor' -f $pcs.Count, $Citire.Citite.OneLine, $Citire.Citite.Json, $cuCauza, ($pcs.Count - $cuCauza - $erori.Count), $erori.Count))
    $L.Add('=== TIPARE (sortate dupa numarul de PC-uri) ===')
    $i = 0
    foreach ($t in $Analiza.Tipare) {
        $i++
        $L.Add(('{0}. [{1} PC] {2}' -f $i, $t.NrPc, $t.Titlu))
        if ($t.Detalii) { $L.Add('   Detalii: ' + $t.Detalii) }
        $L.Add('   PC-uri : ' + (@($t.Pc) -join ', '))
        if ($t.Indiciu) { $L.Add('   Indiciu: ' + $t.Indiciu) }
        if ($t.Actiune) { $L.Add('   Actiune: ' + $t.Actiune) }
    }
    if ($i -eq 0) { $L.Add(' (niciun tipar: problemele nu se repeta pe mai multe PC-uri)') }
    $L.Add('=== SECTII (dupa prefixul numelui PC) ===')
    foreach ($s in $Analiza.Sectii) { $L.Add((' {0,-10} {1,3} PC | {2,3} cu cauza | {3}' -f $s.Sectie, $s.Total, $s.CuCauza, $s.Top)) }
    $L.Add('=== CAZURI IZOLATE (doar pe un PC) ===')
    foreach ($c in $Analiza.Izolate) { $L.Add((' {0} [{1}] {2}: {3}' -f $c.Pc, $c.Scor, $c.Regula, $c.Verdict)) }
    if ($Analiza.Izolate.Count -eq 0) { $L.Add(' (niciunul)') }
    if ($erori.Count -gt 0) {
        $L.Add('=== ITAjutor NU a rulat corect ===')
        foreach ($e in $erori) { $L.Add((' {0}: {1}' -f $e.Pc, @($e.Cauze)[0].Verdict)) }
    }
    if ($Citire.Citite.Invalide -gt 0) { $L.Add(('Linii/documente ITAjutor ignorate (incomplete sau invalide): {0}' -f $Citire.Citite.Invalide)) }
    foreach ($x in $L) {
        $t = ConvertTo-ItaAscii (Protect-ItaText $x)
        if ($t.Length -gt $Latime) { $t = $t.Substring(0, $Latime - 3) + '...' }
        $t
    }
}
