<#
.SYNOPSIS
    Verifica pe un PC Windows real sursele de evenimente folosite de ITAjutor: jurnalul exista, providerul exista,
    ID-urile exista in manifestul providerului; cu -Sabloane afiseaza campurile (Properties) in ordine, ca sa
    confirmi indecsii folositi in lib\Ita.Normalize.ps1 (cei marcati NEVERIFICAT in primul rand).
.DESCRIPTION
    Doar citire, local (Get-WinEvent -ListLog / -ListProvider). Ruleaza ca administrator.
    Rezultatul se trece in README (tabelul de surse) si, daca e confirmat, Verificat = $true in Get-ItaSursa.
.EXAMPLE
    powershell -NoProfile -File .\tools\Test-ItaProviders.ps1 -Sabloane
#>
[CmdletBinding()]
param([switch]$Sabloane)

$root = Split-Path -Parent $PSScriptRoot
. (Join-Path (Join-Path $root 'lib') 'Ita.Collectors.ps1')
$probleme = 0
foreach ($s in Get-ItaSursa) {
    $ids = @($s.Id | Where-Object { $_ })
    $eticheta = '{0,-11} {1,-46} {2,-42} {3}' -f $s.Cat, $s.Log, ([string]$s.Provider + [string](@($s.DoarProvider) -join '/')), ($ids -join ',')
    $stare = @()
    try {
        $log = Get-WinEvent -ListLog $s.Log -ErrorAction Stop
        if (-not $log.IsEnabled) { $stare += 'jurnal DEZACTIVAT' }
    }
    catch { $stare += 'jurnal LIPSA'; $probleme++ }
    $provideri = @($s.Provider | Where-Object { $_ })
    if (-not $provideri.Count) { $provideri = @($s.DoarProvider | Where-Object { $_ -and $_ -notmatch '\*' }) }
    foreach ($nume in $provideri) {
        try {
            $p = Get-WinEvent -ListProvider $nume -ErrorAction Stop
            $definite = @($p.Events | ForEach-Object { [int]$_.Id })
            $lipsa = @($ids | Where-Object { $definite -notcontains [int]$_ })
            # Providerii clasici (EventLog, User32, Tcpip, disk, MsiInstaller...) nu au manifest cu ID-uri.
            if ($lipsa.Count -and $definite.Count) { $stare += ('{0}: ID-uri absente din manifest: {1}' -f $nume, ($lipsa -join ',')); $probleme++ }
            if ($Sabloane) {
                foreach ($e in @($p.Events | Where-Object { $ids -contains [int]$_.Id })) {
                    $campuri = @([regex]::Matches([string]$e.Template, 'name="([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
                    $i = 0
                    '    {0} {1} v{2}: {3}' -f $nume, $e.Id, $e.Version, (@($campuri | ForEach-Object { '{0}={1}' -f ($i++), $_ }) -join ' ')
                }
            }
        }
        catch { $stare += "provider $nume LIPSA"; $probleme++ }
    }
    if (-not $provideri.Count) { $stare += 'provider variabil (verificare manuala)' }
    if ($s.Verificat -eq $false) { $stare += 'NEVERIFICAT in cod' }
    if (-not $stare.Count) { $stare = @('OK') }
    '{0} : {1}' -f $eticheta, ($stare -join '; ')
}
"Probleme: $probleme"
if ($probleme -gt 0) { exit 1 }
