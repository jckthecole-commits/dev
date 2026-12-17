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
    # DoarProvider = nume alternative (ex. BugCheck este doar numele afisat al providerului WER): ajunge unul.
    $alternative = $false
    if (-not $provideri.Count) { $provideri = @($s.DoarProvider | Where-Object { $_ -and $_ -notmatch '\*' }); $alternative = $true }
    $gasiti = 0
    foreach ($nume in $provideri) {
        try { $p = Get-WinEvent -ListProvider $nume -ErrorAction Stop }
        catch { if (-not $alternative) { $stare += "provider $nume LIPSA"; $probleme++ }; continue }
        $gasiti++
        # Providerii clasici (fisier de mesaje) dau ID-ul pe 32 de biti, cu severitatea in bitii de sus; Windows afiseaza
        # doar cei 16 biti de jos. Unii provideri nu isi pot lista evenimentele deloc (exceptie la citire).
        $evp = @()
        try { $evp = @($p.Events) } catch { $evp = @() }
        $definite = @($evp | ForEach-Object { [long]$_.Id -band 0xFFFF })
        $lipsa = @($ids | Where-Object { $definite -notcontains [long]$_ })
        if (-not $evp.Count) { if ($ids.Count) { $stare += ('{0}: nu isi listeaza evenimentele (ID-urile nu pot fi verificate aici)' -f $nume) } }
        elseif ($lipsa.Count) {
            $exemple = (@($definite | Sort-Object -Unique | Select-Object -First 8) -join ',')
            if ($p.Id -eq [guid]::Empty) { $stare += ('{0}: provider clasic, ID-uri nelistate (posibil normal): {1} [listate: {2}]' -f $nume, ($lipsa -join ','), $exemple) }
            else { $stare += ('{0} {1}: ID-uri absente din manifest: {2} [listate: {3}]' -f $nume, $p.Id, ($lipsa -join ','), $exemple); $probleme++ }
        }
        if ($Sabloane) {
            foreach ($e in @($evp | Where-Object { $ids -contains ([long]$_.Id -band 0xFFFF) })) {
                $campuri = @([regex]::Matches([string]$e.Template, 'name="([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
                $i = 0
                '    {0} {1} v{2}: {3}' -f $nume, ([long]$e.Id -band 0xFFFF), $e.Version, (@($campuri | ForEach-Object { '{0}={1}' -f ($i++), $_ }) -join ' ')
            }
        }
    }
    if ($alternative -and $provideri.Count -and -not $gasiti) { $stare += ('niciun provider gasit dintre: ' + ($provideri -join ', ')); $probleme++ }
    if (-not $provideri.Count) { $stare += 'provider variabil (verificare manuala)' }
    if ($s.Verificat -eq $false) { $stare += 'NEVERIFICAT in cod' }
    if (-not $stare.Count) { $stare = @('OK') }
    '{0} : {1}' -f $eticheta, ($stare -join '; ')
}
"Probleme: $probleme"
if ($probleme -gt 0) { exit 1 }
