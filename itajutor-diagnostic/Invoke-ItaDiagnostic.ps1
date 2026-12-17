<#
.SYNOPSIS
    ITAjutor Diagnostic: ce s-a intamplat pe acest PC in ultimele N ore, care e cauza si ce fac acum.

.DESCRIPTION
    Se ruleaza ca SYSTEM (MeshCentral > Run commands > PowerShell). Citeste jurnalele Windows cu filtre pe server
    (Get-WinEvent -FilterHashtable), face o FOTOGRAFIE ACUM a PC-ului, aplica regulile din rules\ItaReguli.psd1
    si afiseaza: VERDICT (top 3 cauze cu dovezi si actiuni), FOTOGRAFIE ACUM, CRONOLOGIE.
    Buget total de timp: 30 s; un colector lent este oprit si raportat.
    NU colecteaza: continut de fisiere, nume de documente, istoric browser, capturi de ecran, parole, mesaje.
    Raportul se salveaza in C:\ProgramData\ITAjutor\diagnostic (ultimele 20).

.PARAMETER Ore
    Fereastra analizata, in ore (1-720). Implicit 24.
.PARAMETER Format
    Text (implicit, max 60 linii), Json (complet) sau OneLine (o linie, pentru Analyze-Fleet).
.PARAMETER Detaliat
    Adauga timpii fiecarui colector si mesajele brute (redactate) in JSON.
.PARAMETER BugetSecunde
    Bugetul total de timp (implicit 30).
.PARAMETER Dosar
    Unde se salveaza rapoartele (implicit C:\ProgramData\ITAjutor\diagnostic).
.PARAMETER FaraSalvare
    Nu salveaza raportul pe disc.
.PARAMETER Secvential
    Ruleaza colectorii unul dupa altul, in acelasi proces (depanare/teste); bugetul nu mai poate opri un colector.

.EXAMPLE
    & 'C:\Program Files\ITAjutor\Diagnostic\Invoke-ItaDiagnostic.ps1' -Ore 24
.EXAMPLE
    & 'C:\Program Files\ITAjutor\Diagnostic\Invoke-ItaDiagnostic.ps1' -Ore 72 -Format OneLine
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 720)][int]$Ore = 24,
    [ValidateSet('Text', 'Json', 'OneLine')][string]$Format = 'Text',
    [switch]$Detaliat,
    [ValidateRange(5, 300)][int]$BugetSecunde = 30,
    [string]$Dosar = '',
    [switch]$FaraSalvare,
    [switch]$Secvential
)

$ProgressPreference = 'SilentlyContinue'
try {
    $lib = Join-Path -Path $PSScriptRoot -ChildPath 'lib'
    foreach ($f in 'Ita.Model', 'Ita.Normalize', 'Ita.Collectors', 'Ita.Rules', 'Ita.Engine', 'Ita.Render') {
        . (Join-Path -Path $lib -ChildPath "$f.ps1")
    }
    if (-not $Dosar) {
        $baza = $env:ProgramData
        if (-not $baza) { $baza = [IO.Path]::GetTempPath() }
        $Dosar = Join-Path -Path (Join-Path -Path $baza -ChildPath 'ITAjutor') -ChildPath 'diagnostic'
    }
    $reguli = Import-ItaReguli -Cale (Join-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath 'rules') -ChildPath 'ItaReguli.psd1')
    $raport = Get-ItaRaport -Ore $Ore -Reguli $reguli -Detaliat:$Detaliat -BugetSecunde $BugetSecunde -Secvential:$Secvential
    $maxLinii = 60
    if (-not $FaraSalvare) { $maxLinii = 59 }
    $text = Format-ItaText -Raport $raport -Detaliat:$Detaliat -MaxLinii $maxLinii
    switch ($Format) {
        'Json' { Format-ItaJson -Raport $raport }
        'OneLine' { Format-ItaOneLine -Raport $raport }
        default { $text }
    }
    if (-not $FaraSalvare) {
        try {
            $cale = Save-ItaRaport -Raport $raport -Dosar $Dosar -Text $text
            if ($Format -eq 'Text') { "Raport salvat: $cale" }
        }
        catch { if ($Format -eq 'Text') { "Raportul NU a putut fi salvat: $($_.Exception.Message)" } }
    }
}
catch {
    # Ultima plasa: tehnicianul primeste o linie clara (si parsabila de Analyze-Fleet), nu un ecran rosu.
    $mesaj = ([string]$_.Exception.Message) -replace '[^\x20-\x7E]', '?'
    if (Get-Command -Name Protect-ItaText -ErrorAction SilentlyContinue) { $mesaj = Protect-ItaText $mesaj }
    if ($Format -eq 'OneLine') { 'ITAJUTOR | {0} | - | 0 | EROARE ITAjutor: {1} | Ruleaza din nou cu -Format Text | EROARE | - | -' -f [Environment]::MachineName, ($mesaj -replace '\|', '/') }
    else { "ITAjutor Diagnostic: EROARE NEPREVAZUTA - $mesaj" }
    exit 1
}
