# ITAjutor Diagnostic - rularea colectorilor cu buget de timp, construirea si salvarea raportului.

function Get-ItaStareColector {
    # Rezultatul unui colector: stare (ok/partial/lent/indisponibil/oprit), timp, evenimente, fapte ACUM.
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Colector, $Iesire, [string]$Stare = 'ok', [string]$Eroare = '', $Erori, [long]$Ms = 0)
    $aver = @(@($Erori) | Where-Object { $_ } | ForEach-Object { ConvertTo-ItaAscii (Protect-ItaText ([string]$_)) } | Select-Object -Unique)
    if ($Stare -ne 'ok') { $aver = @() }
    if ($Stare -eq 'ok' -and $aver.Count -gt 0) { $Stare = 'partial' }
    if ($Stare -eq 'ok' -and $Ms -gt ($Colector.BugetSec * 1000)) { $Stare = 'lent' }
    $ev = @()
    $acum = @{}
    foreach ($o in @($Iesire)) {
        if ($null -eq $o) { continue }
        if ($o.Evenimente) { $ev += @($o.Evenimente) }
        if ($o.Acum) { foreach ($k in $o.Acum.Keys) { $acum[$k] = $o.Acum[$k] } }
    }
    [pscustomobject]@{
        Nume = $Colector.Nume; Stare = $Stare; Ms = $Ms; Numar = $ev.Count
        Eroare = (ConvertTo-ItaAscii (Protect-ItaText $Eroare)); Avertismente = $aver
        Evenimente = $ev; Acum = $acum
    }
}

function Invoke-ItaColector {
    # Ruleaza colectorii. Implicit in paralel (RunspacePool): un colector peste bugetul lui e OPRIT si raportat,
    # la fel toti cei neterminati la expirarea bugetului total. -Secvential: in acelasi runspace (teste cu mock-uri).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Colectori,
        [hashtable]$Parametri = @{},
        [int]$BugetTotalSec = 25,
        [ValidateRange(1, 16)][int]$Paralel = 4,
        [switch]$Secvential
    )
    $ordine = @($Colectori | ForEach-Object { $_.Nume })
    $rezultate = @{}
    if ($Secvential) {
        $termen = [DateTime]::UtcNow.AddSeconds($BugetTotalSec)
        foreach ($c in $Colectori) {
            if ([DateTime]::UtcNow -gt $termen) {
                $rezultate[$c.Nume] = Get-ItaStareColector -Colector $c -Stare 'oprit' -Eroare 'nu a mai rulat: bugetul total de timp s-a terminat'
                continue
            }
            $sw = [Diagnostics.Stopwatch]::StartNew()
            $erori = @(); $iesire = @(); $stare = 'ok'; $eroare = ''
            try {
                # 2>&1, nu -ErrorVariable: -ErrorVariable aduna si erorile prinse in try/catch in colector
                # (ex. NoMatchingEventsFound, normal), iar colectorul ar aparea "partial" fara motiv.
                $tot = @(& { $ErrorActionPreference = 'Continue'; & $c.Functie @Parametri } 2>&1)
                $erori = @($tot | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
                $iesire = @($tot | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })
            }
            catch { $stare = 'indisponibil'; $eroare = $_.Exception.Message }
            $sw.Stop()
            $rezultate[$c.Nume] = Get-ItaStareColector -Colector $c -Iesire $iesire -Stare $stare -Eroare $eroare -Erori $erori -Ms $sw.ElapsedMilliseconds
        }
    }
    else {
        $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault2()
        # Modulele colectorilor se importa explicit la deschiderea fiecarui runspace. Incarcarea automata a aceluiasi modul
        # din mai multe runspace-uri in paralel esueaza uneori in 5.1 ("command was found in the module ... could not be
        # loaded"), observat pe un Windows real: colectorul iesea "partial" fara motiv.
        $module = @(Get-Module -ListAvailable -Name 'Microsoft.PowerShell.Management', 'Microsoft.PowerShell.Utility', 'Microsoft.PowerShell.Diagnostics', 'CimCmdlets', 'DnsClient' | Select-Object -ExpandProperty Name -Unique)
        if ($module.Count) { $iss.ImportPSModule([string[]]$module) }
        foreach ($fn in @(Get-ChildItem -Path Function: | Where-Object { $_.Name -like '*-Ita*' })) {
            $iss.Commands.Add((New-Object System.Management.Automation.Runspaces.SessionStateFunctionEntry -ArgumentList $fn.Name, $fn.Definition))
        }
        $pool = [runspacefactory]::CreateRunspacePool(1, $Paralel, $iss, $Host)
        $pool.Open()
        $pornit = [hashtable]::Synchronized(@{})
        # Colectorul isi masoara singur durata (ora de start e scrisa din runspace, dupa ce bucla a citit ceasul).
        $invelis = {
            param($Functie, $Parametri, $Pornit, $Nume)
            $Pornit[$Nume] = [DateTime]::UtcNow
            try { & $Functie @Parametri } finally { $Pornit[$Nume + '|ms'] = [long]([DateTime]::UtcNow - $Pornit[$Nume]).TotalMilliseconds }
        }
        $joburi = @(foreach ($c in $Colectori) {
                $ps = [powershell]::Create()
                $ps.RunspacePool = $pool
                [void]$ps.AddScript($invelis).AddArgument($c.Functie).AddArgument($Parametri).AddArgument($pornit).AddArgument($c.Nume)
                [pscustomobject]@{ C = $c; PS = $ps; H = $ps.BeginInvoke(); Gata = $false }
            })
        $termen = [DateTime]::UtcNow.AddSeconds($BugetTotalSec)
        $toateTerminate = $true
        while (@($joburi | Where-Object { -not $_.Gata }).Count -gt 0) {
            $acum = [DateTime]::UtcNow
            foreach ($j in @($joburi | Where-Object { -not $_.Gata })) {
                $nume = $j.C.Nume
                $ms = 0
                if ($pornit.ContainsKey($nume)) { $ms = [math]::Max(0, [long]($acum - $pornit[$nume]).TotalMilliseconds) }
                if ($pornit.ContainsKey("$nume|ms")) { $ms = [long]$pornit["$nume|ms"] }
                if ($j.H.IsCompleted) {
                    $iesire = $null; $stare = 'ok'; $eroare = ''
                    try { $iesire = $j.PS.EndInvoke($j.H) }
                    catch {
                        $stare = 'indisponibil'
                        $eroare = $_.Exception.Message
                        if ($_.Exception.InnerException) { $eroare = $_.Exception.InnerException.Message }
                    }
                    $rezultate[$nume] = Get-ItaStareColector -Colector $j.C -Iesire $iesire -Stare $stare -Eroare $eroare -Erori @($j.PS.Streams.Error) -Ms $ms
                    $j.PS.Dispose()
                    $j.Gata = $true
                }
                elseif ($ms -gt ($j.C.BugetSec * 1000)) {
                    [void]$j.PS.BeginStop($null, $null)
                    $rezultate[$nume] = Get-ItaStareColector -Colector $j.C -Stare 'oprit' -Eroare ('depasit bugetul de {0} s' -f $j.C.BugetSec) -Ms $ms
                    $j.Gata = $true; $toateTerminate = $false
                }
                elseif ($acum -gt $termen) {
                    [void]$j.PS.BeginStop($null, $null)
                    $rezultate[$nume] = Get-ItaStareColector -Colector $j.C -Stare 'oprit' -Eroare 'bugetul total de timp s-a terminat' -Ms $ms
                    $j.Gata = $true; $toateTerminate = $false
                }
            }
            Start-Sleep -Milliseconds 25
        }
        # Un colector oprit poate bloca inchiderea: inchidem asincron si nu asteptam.
        if ($toateTerminate) { $pool.Dispose() } else { [void]$pool.BeginClose($null, $null) }
    }
    foreach ($n in $ordine) { $rezultate[$n] }
}

function ConvertTo-ItaRaport {
    # Din evenimente (model comun) + fapte ACUM + reguli => raportul complet (folosit de toate rendererele).
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][object[]]$Evenimente = @(),
        [hashtable]$Acum = @{},
        [Parameter(Mandatory)][hashtable]$Reguli,
        [Parameter(Mandatory)][datetime]$De,
        [Parameter(Mandatory)][datetime]$Pana,
        [AllowEmptyCollection()][object[]]$Colectori = @(),
        [string]$Pc = [Environment]::MachineName,
        [long]$DurataMs = 0
    )
    $inFereastra = @($Evenimente | Where-Object { $_.Time -ge $De -and $_.Time -le $Pana })
    $cauze = @(Invoke-ItaReguli -Evenimente $inFereastra -Acum $Acum -Reguli $Reguli -De $De -Pana $Pana)
    # Fara cauza gasita, dar cu colectori picati: nu afirmam "nimic anormal" pe date lipsa.
    $picati = @($Colectori | Where-Object { $_.Stare -in 'indisponibil', 'oprit' })
    if ($picati.Count -gt 0 -and $cauze[0].Regula -eq $Reguli.NimicGasit.Regula -and $Reguli.DateIncomplete) {
        $d = $Reguli.DateIncomplete
        $val = @{ Colectori = (@($picati | ForEach-Object { $_.Nume }) -join ', ') }
        $cauze = @([pscustomobject]@{
                Regula = [string]$d.Regula; Scor = [int]$d.Scor; Script = ''; Cheie = ''; Ora = $null
                Verdict = Format-ItaSablon -Text $d.Verdict -Valori $val
                Actiune = Format-ItaSablon -Text $d.Actiune -Valori $val
                Dovezi = @($picati | ForEach-Object { ConvertTo-ItaAscii (Protect-ItaText ('colector {0}: {1} - {2}' -f $_.Nume, $_.Stare, $_.Eroare)) })
            })
    }
    $prima = $cauze[0]
    $utilizator = [string]$Acum.Utilizator
    if (-not $utilizator) { $utilizator = '-' }
    $ore = [int][math]::Round(($Pana - $De).TotalHours)
    [pscustomobject]@{
        Instrument = 'ITAjutor Diagnostic'
        Versiune   = Get-ItaVersiune
        Pc         = [string]$Pc
        Utilizator = $utilizator
        Generat    = $Pana
        Ore        = $ore
        De         = $De
        Pana       = $Pana
        Scor       = $prima.Scor
        Regula     = $prima.Regula
        Verdict    = $prima.Verdict
        Actiune    = $prima.Actiune
        Cauze      = $cauze
        Acum       = $Acum
        Evenimente = @(Merge-ItaEveniment -Evenimente $inFereastra | Sort-Object First, Provider, Id, Summary)
        Colectori  = @($Colectori | Select-Object Nume, Stare, Ms, Numar, Eroare, Avertismente)
        DurataMs   = $DurataMs
    }
}

function Get-ItaRaport {
    # Diagnosticul complet pe PC-ul curent: colectori -> reguli -> raport.
    [CmdletBinding()]
    param(
        [ValidateRange(1, 720)][int]$Ore = 24,
        [Parameter(Mandatory)][hashtable]$Reguli,
        [switch]$Detaliat,
        [ValidateRange(5, 300)][int]$BugetSecunde = 30,
        [switch]$Secvential,
        [int]$MaxEvents = 300
    )
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $pana = Get-Date
    $de = $pana.AddHours(-$Ore)
    $param = @{ De = $de; Max = $MaxEvents; Config = $Reguli; Detaliat = [bool]$Detaliat }
    # 5 s raman pentru reguli, afisare si salvare.
    $buget = [math]::Max(3, $BugetSecunde - 5)
    $rez = @(Invoke-ItaColector -Colectori (Get-ItaColectorLista) -Parametri $param -BugetTotalSec $buget -Secvential:$Secvential)
    $ev = @()
    $fapte = @{}
    foreach ($r in $rez) {
        $ev += @($r.Evenimente)
        foreach ($k in $r.Acum.Keys) { $fapte[$k] = $r.Acum[$k] }
    }
    $sw.Stop()
    ConvertTo-ItaRaport -Evenimente $ev -Acum $fapte -Reguli $Reguli -De $de -Pana $pana -Colectori $rez -DurataMs $sw.ElapsedMilliseconds
}

function Save-ItaRaport {
    # Salveaza .json + .txt in dosarul de rapoarte; pastreaza ultimele $Pastreaza rapoarte. Dosarul e restrictionat la SYSTEM + Administratori.
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Raport, [Parameter(Mandatory)][string]$Dosar, [string[]]$Text = @(), [int]$Pastreaza = 20)
    if (-not (Test-Path -LiteralPath $Dosar)) {
        $null = New-Item -ItemType Directory -Path $Dosar -Force
        if ($env:OS -eq 'Windows_NT') {
            # Rapoartele contin nume de utilizatori/IP-uri: fara acces pentru utilizatorii obisnuiti (SID-uri, independent de limba).
            $null = & icacls.exe $Dosar /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' 2>&1
        }
    }
    $nume = 'diag-{0}-{1}' -f ($Raport.Pc -replace '[^\w\-]', '_'), $Raport.Generat.ToString('yyyyMMdd-HHmmss', [Globalization.CultureInfo]::InvariantCulture)
    $json = Join-Path -Path $Dosar -ChildPath ($nume + '.json')
    Set-Content -LiteralPath $json -Value (Format-ItaJson -Raport $Raport) -Encoding ASCII
    Set-Content -LiteralPath (Join-Path -Path $Dosar -ChildPath ($nume + '.txt')) -Value $Text -Encoding ASCII
    # Ordinea dupa marca de timp din nume (ultimele 15 caractere: yyyyMMdd-HHmmss), nu dupa numele PC-ului
    # (un PC redenumit nu trebuie sa-si stearga rapoartele noi) si nici dupa LastWriteTime (copieri/restaurari).
    foreach ($ext in 'diag-*.json', 'diag-*.txt') {
        Get-ChildItem -LiteralPath $Dosar -Filter $ext | Where-Object { $_.BaseName.Length -ge 15 } |
            Sort-Object -Property @{ Expression = { $_.BaseName.Substring($_.BaseName.Length - 15) } } -Descending |
            Select-Object -Skip $Pastreaza | Remove-Item -Force
    }
    $json
}
