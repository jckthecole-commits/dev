<#
.SYNOPSIS
    ITAjutor - analiza de flota: gaseste tipare in rezultatele ITAjutor Diagnostic de pe mai multe PC-uri.
.DESCRIPTION
    Primeste textul lipit din MeshCentral (iesirea "Run commands" pentru un grup de PC-uri), in format
    OneLine sau Json, amestecat cu orice alt text. Pentru fiecare PC se pastreaza ultimul rezultat.
    Gaseste: aceeasi cauza pe mai multe PC-uri (cu grupare in timp), aceeasi imprimanta/partajare sau
    acelasi server, un val de probleme diferite in acelasi interval, sectii afectate (prefixul numelui PC).
    Ruleaza pe PC-ul tehnicianului, nu pe PC-urile analizate. Nu foloseste reteaua.
.PARAMETER Cale
    Fisier(e) text cu iesirea lipita din MeshCentral.
.PARAMETER Text
    Text primit pe pipeline (ex.: Get-Clipboard | .\Analyze-Fleet.ps1).
.PARAMETER FereastraMinute
    Cat de apropiate in timp trebuie sa fie cazurile ca sa fie "grupate" (implicit 30).
.PARAMETER MinimPc
    De la cate PC-uri o cauza devine tipar (implicit 2).
.PARAMETER SectieRegex
    Regex pentru sectie din numele PC-ului; grupul numit 's' este sectia. Implicit: tot ce e inainte de
    numarul final (ATI-07 -> ATI, CARDIO-PC12 -> CARDIO-PC).
.EXAMPLE
    .\Analyze-Fleet.ps1 -Cale .\lipire-meshcentral.txt
.EXAMPLE
    Get-Clipboard | .\Analyze-Fleet.ps1 -FereastraMinute 15
#>
[CmdletBinding(DefaultParameterSetName = 'Text')]
param(
    [Parameter(ParameterSetName = 'Cale', Mandatory = $true, Position = 0)][string[]]$Cale,
    [Parameter(ParameterSetName = 'Text', ValueFromPipeline = $true)][AllowEmptyString()][string[]]$Text,
    [ValidateRange(1, 1440)][int]$FereastraMinute = 30,
    [ValidateRange(2, 1000)][int]$MinimPc = 2,
    [string]$SectieRegex = '^(?<s>.+?)[-_]?\d+$'
)
begin {
    $ErrorActionPreference = 'Stop'
    $lib = Join-Path $PSScriptRoot 'lib'
    foreach ($f in 'Ita.Model.ps1', 'Ita.Rules.ps1', 'Ita.Fleet.ps1') { . (Join-Path $lib $f) }
    $linii = New-Object System.Collections.Generic.List[string]
}
process {
    foreach ($t in @($Text)) { if ($null -ne $t) { foreach ($x in ($t -split "`r?`n")) { $linii.Add($x) } } }
}
end {
    if ($PSCmdlet.ParameterSetName -eq 'Cale') {
        foreach ($c in $Cale) { foreach ($x in (Get-Content -LiteralPath $c)) { $linii.Add($x) } }
    }
    $indicii = Get-ItaIndiciuFlota -Reguli (Import-ItaReguli -Cale (Join-Path (Join-Path $PSScriptRoot 'rules') 'ItaReguli.psd1'))
    $citire = ConvertFrom-ItaFlota -Linii $linii.ToArray()
    if ($citire.Pc.Count -eq 0) {
        'ITAjutor Analiza flota: nu am gasit niciun rezultat ITAjutor (linii "ITAJUTOR | ..." sau JSON) in textul primit.'
        return
    }
    $analiza = Get-ItaFlotaTipar -Pc $citire.Pc -FereastraMinute $FereastraMinute -MinimPc $MinimPc -SectieRegex $SectieRegex -Indicii $indicii
    Format-ItaFlota -Citire $citire -Analiza $analiza
}
