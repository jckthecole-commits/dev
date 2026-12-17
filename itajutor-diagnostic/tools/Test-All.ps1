<#
.SYNOPSIS
    Ruleaza toate verificarile ITAjutor Diagnostic: Pester 5 (reguli, deduplicare, redactare, colectori, fereastra
    de timp, flota, renderere) + calitate (parser, ASCII, compatibilitate 5.1, comenzi interzise, PSScriptAnalyzer)
    + exemplele din README sunt la zi.
.DESCRIPTION
    Merge in Windows PowerShell 5.1 si in PowerShell 7 (Windows sau Linux: sursele Windows sunt simulate).
    Cere modulele Pester 5.x si PSScriptAnalyzer (instalare: vezi README, sectiunea Teste).
    Iese cu codul 0 doar daca totul trece.
.PARAMETER RezultateXml
    Optional: fisier NUnit XML pentru CI.
.EXAMPLE
    powershell -NoProfile -File .\tools\Test-All.ps1
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseCompatibleCommands', '', Justification = 'Invoke-Pester -Configuration este din Pester 5, importat explicit mai jos; profilul 5.1 al analizorului cunoaste doar Pester 3.4 din Windows.')]
[CmdletBinding()]
param([string]$RezultateXml = '')

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$pester = Get-Module -ListAvailable -Name Pester | Where-Object { $_.Version.Major -eq 5 } | Sort-Object Version -Descending | Select-Object -First 1
if (-not $pester) { throw 'Lipseste Pester 5: Install-Module Pester -RequiredVersion 5.9.2 -Scope CurrentUser -SkipPublisherCheck' }
Import-Module $pester.Path -Force

$cfg = New-PesterConfiguration
$cfg.Run.Path = (Join-Path $root 'tests')
$cfg.Run.PassThru = $true
$cfg.Output.Verbosity = 'Normal'
if ($RezultateXml) {
    $cfg.TestResult.Enabled = $true
    $cfg.TestResult.OutputFormat = 'NUnitXml'
    $cfg.TestResult.OutputPath = $RezultateXml
}
$r = Invoke-Pester -Configuration $cfg

$readme = & (Join-Path $PSScriptRoot 'Update-ReadmeExamples.ps1') -Verifica
'Pester: {0} trecute, {1} esuate, {2} sarite | README la zi: {3} | PowerShell {4}' -f $r.PassedCount, $r.FailedCount, $r.SkippedCount, $readme, $PSVersionTable.PSVersion
if ($r.FailedCount -gt 0 -or $r.Result -ne 'Passed' -or -not $readme) { exit 1 }
exit 0
