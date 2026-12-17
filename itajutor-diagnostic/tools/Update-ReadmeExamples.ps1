<#
.SYNOPSIS
    Regenereaza exemplele de iesire din README.md din fixture-uri (tests\fixtures), ca documentatia sa arate
    exact ce produce codul. Blocurile sunt intre <!-- EXEMPLU:nume --> si <!-- /EXEMPLU -->.
.PARAMETER Verifica
    Nu scrie nimic: intoarce $true daca README e la zi, altfel $false (si afiseaza blocurile diferite).
.EXAMPLE
    pwsh -File .\tools\Update-ReadmeExamples.ps1
#>
[CmdletBinding()]
param([switch]$Verifica)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
foreach ($f in 'Ita.Model', 'Ita.Normalize', 'Ita.Collectors', 'Ita.Rules', 'Ita.Engine', 'Ita.Render', 'Ita.Fleet') { . (Join-Path (Join-Path $root 'lib') "$f.ps1") }
. (Join-Path $PSScriptRoot 'ItaFixture.ps1')
$readme = Join-Path $root 'README.md'
$fix = Join-Path $root 'tests'
$fix = Join-Path $fix 'fixtures'
$ev = Join-Path $fix 'evenimente'

# Iesire independenta de limba sistemului (separatorul zecimal), ca README sa fie identic pe orice PC.
$cultura = [Threading.Thread]::CurrentThread.CurrentCulture
[Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::InvariantCulture
try {
    $reguli = Import-ItaReguli -Cale (Join-Path (Join-Path $root 'rules') 'ItaReguli.psd1')
    $ati = Get-ItaRaportDinFixture -Cale (Join-Path $ev 'pc-ati-07.json') -Reguli $reguli
    $card = Get-ItaRaportDinFixture -Cale (Join-Path $ev 'pc-card-03.json') -Reguli $reguli -Detaliat
    $lab = Get-ItaRaportDinFixture -Cale (Join-Path $ev 'pc-lab-02-sanatos.json') -Reguli $reguli
    # Fragment JSON: aceleasi campuri ca raportul complet, cu listele scurtate (complet ar avea sute de linii).
    $frag = [ordered]@{}
    foreach ($p in $ati.PSObject.Properties) { $frag[$p.Name] = $p.Value }
    $frag.Cauze = @($ati.Cauze | Select-Object -First 1)
    $frag.Evenimente = @($ati.Evenimente | Select-Object -First 2)
    $frag.Colectori = @($ati.Colectori | Select-Object -First 2)
    $blocuri = [ordered]@{
        'ati-07-text'     = @(Format-ItaText -Raport $ati)
        'card-03-text'    = @(Format-ItaText -Raport $card -Detaliat)
        'lab-02-text'     = @(Format-ItaText -Raport $lab)
        'oneline'         = @((Format-ItaOneLine -Raport $ati), (Format-ItaOneLine -Raport $card), (Format-ItaOneLine -Raport $lab))
        'json-fragment'   = @((Format-ItaJson -Raport ([pscustomobject]$frag)) -split "`r?`n")
        'flota'           = @(& (Join-Path $root 'Analyze-Fleet.ps1') -Cale (Join-Path (Join-Path $fix 'flota') 'lipire-meshcentral.txt'))
    }
}
finally { [Threading.Thread]::CurrentThread.CurrentCulture = $cultura }

$text = [IO.File]::ReadAllText($readme)
$nl = "`n"
if ($text.Contains("`r`n")) { $nl = "`r`n" }
$rau = @()
foreach ($nume in $blocuri.Keys) {
    $rx = '(?s)(<!-- EXEMPLU:' + [regex]::Escape($nume) + ' -->\r?\n```text\r?\n)(.*?)(```\r?\n<!-- /EXEMPLU -->)'
    $m = [regex]::Match($text, $rx)
    if (-not $m.Success) { $rau += "$nume (marcaj lipsa)"; continue }
    $nou = (@($blocuri[$nume]) -join $nl) + $nl
    $vechi = $m.Groups[2].Value
    $va = $vechi -replace '\r\n', "`n"
    $vb = $nou -replace '\r\n', "`n"
    if ($va -ne $vb -and $nume -eq 'json-fragment') {
        # JSON: comparatie semantica (Windows PowerShell 5.1 si PowerShell 7 indenteaza diferit).
        try { $va = ($vechi | ConvertFrom-Json) | ConvertTo-Json -Depth 8 -Compress; $vb = ($nou | ConvertFrom-Json) | ConvertTo-Json -Depth 8 -Compress } catch { $va = 'JSON invalid in README' }
    }
    if ($va -eq $vb) { continue }
    $rau += $nume
    if ($Verifica) {
        # Unde difera: primul caracter diferit, cu context (util cand difera doar pe alta versiune de PowerShell).
        $i = 0
        while ($i -lt [math]::Min($va.Length, $vb.Length) -and $va[$i] -eq $vb[$i]) { $i++ }
        $st = [math]::Max(0, $i - 60)
        Write-Warning ('{0}: difera la caracterul {1}{2}  README: {3}{2}  acum  : {4}' -f $nume, $i, [Environment]::NewLine, $va.Substring($st, [math]::Min(180, $va.Length - $st)), $vb.Substring($st, [math]::Min(180, $vb.Length - $st)))
    }
    if (-not $Verifica) { $text = $text.Substring(0, $m.Groups[2].Index) + $nou + $text.Substring($m.Groups[3].Index) }
}
if ($Verifica) {
    if ($rau.Count -gt 0) { Write-Warning ('README nu e la zi; blocuri diferite: ' + ($rau -join ', ') + '. Ruleaza tools\Update-ReadmeExamples.ps1') }
    return ($rau.Count -eq 0)
}
if ($rau | Where-Object { $_ -like '*marcaj lipsa*' }) { throw ('Marcaje lipsa in README: ' + ($rau -join ', ')) }
[IO.File]::WriteAllText($readme, $text, (New-Object System.Text.UTF8Encoding $false))
'Actualizat: ' + ($(if ($rau.Count) { $rau -join ', ' } else { 'nimic (era la zi)' }))
