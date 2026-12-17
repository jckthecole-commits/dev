# Pester 5: colectorii si rularea lor. Get-WinEvent / CIM / ping / w32tm sunt simulate din fixture-uri,
# deci testele ruleaza si pe Linux (pwsh) si pe Windows PowerShell 5.1.

BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    foreach ($f in 'Ita.Model.ps1', 'Ita.Normalize.ps1', 'Ita.Collectors.ps1', 'Ita.Rules.ps1', 'Ita.Engine.ps1', 'Ita.Render.ps1') { . (Join-Path (Join-Path $root 'lib') $f) }
    . (Join-Path (Join-Path $root 'tools') 'ItaFixture.ps1')
    $fx = Join-Path (Join-Path (Join-Path $root 'tests') 'fixtures') 'evenimente'
    $script:fxAti = Get-ItaFixture -Cale (Join-Path $fx 'pc-ati-07.json')
    $script:fxCard = Get-ItaFixture -Cale (Join-Path $fx 'pc-card-03.json')
    $script:fx = $script:fxAti
    $script:reguli = Import-ItaReguli -Cale (Join-Path (Join-Path $root 'rules') 'ItaReguli.psd1')
    $script:acumFix = [datetime]'2026-12-17T12:00:00'

    # Pe Linux comenzile Windows lipsesc: inlocuitori goi, ca Mock sa aiba ce suprascrie.
    $script:stuburi = @()
    if (-not (Get-Command -Name Get-WinEvent -ErrorAction SilentlyContinue)) {
        function global:Get-WinEvent { [CmdletBinding()] param([hashtable[]]$FilterHashtable, [string[]]$LogName, [string]$FilterXPath, [long]$MaxEvents) }
        $script:stuburi += 'Get-WinEvent'
    }
    if (-not (Get-Command -Name Get-CimInstance -ErrorAction SilentlyContinue)) {
        function global:Get-CimInstance { [CmdletBinding()] param([string]$ClassName, [string]$Filter, [string[]]$Property, [uint32]$OperationTimeoutSec) }
        $script:stuburi += 'Get-CimInstance'
    }

    Mock Get-WinEvent { Get-ItaFakeWinEvent -Fixture $script:fx -FilterHashtable (@($FilterHashtable)[0]) -LogName $LogName -FilterXPath $FilterXPath -MaxEvents $MaxEvents }
    Mock Get-CimInstance {
        $acum = $script:acumFix
        switch ($ClassName) {
            'Win32_OperatingSystem' { [pscustomobject]@{ LastBootUpTime = $acum.AddHours(-50); FreePhysicalMemory = 3400000; TotalVisibleMemorySize = 8300000 } }
            'Win32_Service' {
                if ($Filter) { [pscustomobject]@{ Name = 'Spooler'; State = 'Running' } }
                else {
                    [pscustomobject]@{ Name = 'Spooler'; DisplayName = 'Print Spooler'; StartMode = 'Auto'; State = 'Running' }
                    [pscustomobject]@{ Name = 'AtlasAgent'; DisplayName = 'ATLASmed Agent'; StartMode = 'Auto'; State = 'Stopped' }
                    [pscustomobject]@{ Name = 'gupdate'; DisplayName = 'Google Update Service (gupdate)'; StartMode = 'Auto'; State = 'Stopped' }
                }
            }
            'Win32_Printer' {
                [pscustomobject]@{ Name = 'HP LaserJet ATI-1'; WorkOffline = $false; PrinterStatus = 3 }
                [pscustomobject]@{ Name = '\\srv-print01\HP-ATI-2'; WorkOffline = $true; PrinterStatus = 7 }
            }
            'Win32_PrintJob' {
                [pscustomobject]@{ Name = 'HP LaserJet ATI-1, 12'; TimeSubmitted = (Get-Date).AddMinutes(-41); StatusMask = 0 }
                [pscustomobject]@{ Name = 'HP LaserJet ATI-1, 13'; TimeSubmitted = (Get-Date).AddMinutes(-2); StatusMask = 0 }
            }
            'Win32_NetworkAdapterConfiguration' { [pscustomobject]@{ IPAddress = @('10.20.30.41', 'fe80::1c2d:3e4f:5a6b:7c8d'); DefaultIPGateway = @('10.20.30.1'); DNSServerSearchOrder = @('10.20.0.10', '10.20.0.11') } }
            'Win32_ComputerSystem' { [pscustomobject]@{ Domain = 'spital.local'; PartOfDomain = $true; UserName = 'SPITAL\ana.pop' } }
            'Win32_LogicalDisk' { [pscustomobject]@{ DeviceID = 'C:'; Size = 118GB; FreeSpace = 45GB } }
            'Win32_DiskDrive' { [pscustomobject]@{ Model = 'WDC WD10EZEX-08WN4A0'; Status = 'OK' } }
            'Win32_Processor' { [pscustomobject]@{ LoadPercentage = 12 } }
        }
    }
    Mock Test-ItaPing { $true }
    Mock Test-ItaDnsServer { $true }
    Mock Test-ItaRestartInAsteptare { $true }
    Mock Get-ItaUnitatiMapate { [pscustomobject]@{ Litera = 'Z:'; Cale = '\\srv-fs01\date' } }
    Mock Invoke-ItaExe { if ($Argumente -like '/query*') { "DC01.spital.local,0x8`r`n" } else { "Tracking DC01.spital.local [10.20.0.10:123].`r`n12:00:00, +00.2120345s`r`n" } }
    Mock Get-ItaProcesCpu { [pscustomobject]@{ Nume = 'ATLASmed'; Cpu = 3; RamMB = 420 }; [pscustomobject]@{ Nume = 'chrome'; Cpu = 6; RamMB = 850 } }
}

AfterAll {
    foreach ($s in $script:stuburi) { Remove-Item -LiteralPath "Function:\$s" -ErrorAction SilentlyContinue }
}

Describe 'Get-ItaWinEvent: interogari filtrate pe server' {
    BeforeEach { $script:fx = $script:fxAti }
    It 'FilterHashtable cu LogName, ProviderName, Id, Level, StartTime si MaxEvents' {
        $de = [datetime]'2026-12-16T12:00:00'
        $s = @(Get-ItaSursa -Categorie 'Imprimare') | Where-Object { $_.Log -like '*PrintService*' }
        $null = @(Get-ItaWinEvent -Sursa $s -De $de -Max 50)
        Should -Invoke Get-WinEvent -Times 1 -Exactly -ParameterFilter {
            $h = @($FilterHashtable)[0]
            $h.LogName -eq 'Microsoft-Windows-PrintService/Admin' -and $h.StartTime -eq $de -and $MaxEvents -eq 50 -and @($h.Level).Count -gt 0
        }
    }
    It 'Security 4624: XPath cu LogonType 2/7/10 si ora UTC (fara Where-Object pe jurnal)' {
        $s = @(Get-ItaSursa -Categorie 'Cont') | Where-Object { @($_.Id) -contains 4624 }
        $r = @(Get-ItaWinEvent -Sursa $s -De ([datetime]'2026-12-16T12:00:00') -Max 300)
        $r.Count | Should -Be 4
        Should -Invoke Get-WinEvent -Times 1 -Exactly -ParameterFilter {
            $LogName -eq 'Security' -and $FilterXPath -match "Data\[@Name='LogonType'\]='2'" -and $FilterXPath -match "='10'" -and $FilterXPath -match "@SystemTime>='\d{4}-\d\d-\d\dT[\d:.]+Z'"
        }
    }
    It 'NoMatchingEventsFound -> niciun eveniment si nicio eroare' {
        $s = @{ Cat = 'Retea'; Log = 'System'; Provider = 'Tcpip'; Id = 4199 }
        # 2>&1 vede doar erorile scrise efectiv (-ErrorVariable le-ar aduna si pe cele prinse intern).
        $tot = @(Get-ItaWinEvent -Sursa $s -De ([datetime]'2026-12-16T12:00:00') 2>&1)
        $tot.Count | Should -Be 0
    }
    It 'jurnal inexistent pe PC -> ignorat (nu e eroare)' {
        $script:fx = Get-ItaFixture -Cale (Join-Path (Join-Path (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'tests') 'fixtures') 'evenimente') 'pc-ati-07.json')
        $script:fx.JurnaleLipsa = @('Microsoft-Windows-WLAN-AutoConfig/Operational')
        $s = @(Get-ItaSursa -Categorie 'Retea') | Where-Object { $_.Log -like '*WLAN*' }
        { Get-ItaWinEvent -Sursa $s -De ([datetime]'2026-12-16T12:00:00') } | Should -Not -Throw
    }
    It 'acces refuzat -> exceptie (colectorul o raporteaza)' {
        $script:fx = $script:fxCard
        $s = @(Get-ItaSursa -Categorie 'Cont')[0]
        { Get-ItaWinEvent -Sursa $s -De ([datetime]'2026-12-16T12:00:00') } | Should -Throw '*unauthorized*'
    }
}

Describe 'Colectori pe fixture-ul ATI-07' {
    BeforeEach { $script:fx = $script:fxAti }
    It 'Imprimare: evenimente normalizate, cozi blocate, imprimante offline, fara nume de documente' {
        $r = Get-ItaColImprimare -De ([datetime]'2026-12-16T12:00:00') -Config $script:reguli
        @($r.Evenimente).Count | Should -Be 2
        ($r.Evenimente | ForEach-Object { $_.Summary }) -join ' ' | Should -Not -Match 'Ionescu|Fisa|docx'
        ($r.Evenimente | Where-Object Id -eq 372).Campuri.Imprimanta | Should -BeExactly 'HP LaserJet ATI-1'
        $r.Acum.SpoolerRuleaza | Should -BeTrue
        $r.Acum.ImprimanteOffline | Should -Be @('\\srv-print01\HP-ATI-2')
        $r.Acum.CoziBlocate | Should -Be @('HP LaserJet ATI-1')
        $r.Acum.CoziBlocateText[0] | Should -Match '^HP LaserJet ATI-1 \(1 joburi, 4[01] min\)$'
        Should -Invoke Get-CimInstance -Times 0 -ParameterFilter { $Property -contains 'Document' }
    }
    It 'Servicii: harta nume afisat -> nume scurt si serviciile Automatic oprite (fara cele ignorate)' {
        $r = Get-ItaColServicii -De ([datetime]'2026-12-16T12:00:00') -Config $script:reguli
        @($r.Evenimente | ForEach-Object { $_.Campuri.Serviciu } | Select-Object -Unique) | Should -Be @('Spooler')
        $r.Acum.ServiciiAutoOprite | Should -Be @('AtlasAgent')
    }
    It 'Retea: IP/gateway/DNS si unitatile mapate' {
        $r = Get-ItaColRetea -De ([datetime]'2026-12-16T12:00:00')
        $r.Acum.Ip | Should -BeExactly '10.20.30.41'
        $r.Acum.Gateway | Should -BeExactly '10.20.30.1'
        $r.Acum.FaraGateway | Should -BeFalse
        $r.Acum.GatewayRaspunde | Should -BeTrue
        $r.Acum.DnsRaspunde | Should -BeTrue
        $r.Acum.UnitatiRetea | Should -Be @('Z: \\srv-fs01\date OK')
        $r.Acum.GatewayCazut | Should -BeFalse
    }
    It 'Retea: gateway fara raspuns la ping dar DNS care raspunde = ping blocat, nu retea cazuta' {
        Mock Test-ItaPing { $false }
        (Get-ItaColRetea -De ([datetime]'2026-12-16T12:00:00')).Acum.GatewayCazut | Should -BeFalse
        Mock Test-ItaDnsServer { $false }
        (Get-ItaColRetea -De ([datetime]'2026-12-16T12:00:00')).Acum.GatewayCazut | Should -BeTrue
    }
    It 'Ora: sursa curatata si decalajul in secunde' {
        $r = Get-ItaColOra -De ([datetime]'2026-12-16T12:00:00')
        $r.Acum.SursaOra | Should -BeExactly 'DC01.spital.local'
        $r.Acum.DecalajOraSec | Should -Be 0.2
    }
    It 'Ora: decalaj cu virgula zecimala (Windows in romana) si negativ' {
        Mock Invoke-ItaExe { if ($Argumente -like '/query*') { "DC01.spital.local,0x8`r`n" } else { "Urmarire DC01.spital.local [10.20.0.10:123].`r`n12:00:00, -134,5120345s`r`n" } }
        $r = Get-ItaColOra -De ([datetime]'2026-12-16T12:00:00')
        $r.Acum.DecalajOraSec | Should -Be -134.5
        $r.Acum.DecalajOraAbsSec | Should -Be 134.5
    }
    It 'Disc si Sistem: spatiu, SMART, CPU, RAM, utilizator, top procese' {
        $d = Get-ItaColDisc -De ([datetime]'2026-12-16T12:00:00')
        $d.Acum.DiscSistemLiberProcent | Should -Be 38
        @($d.Acum.DiscFizicProbleme).Count | Should -Be 0
        @($d.Evenimente | Where-Object Id -eq 153).Count | Should -Be 2
        $s = Get-ItaColSistem -De ([datetime]'2026-12-16T12:00:00')
        $s.Acum.CpuProcent | Should -Be 12
        $s.Acum.RamLiberProcent | Should -Be 41
        $s.Acum.Utilizator | Should -BeExactly 'SPITAL\ana.pop'
        $s.Acum.TopProcese[0] | Should -BeExactly 'chrome 6% 850 MB'
    }
}

Describe 'Fereastra de timp' {
    BeforeEach { $script:fx = $script:fxCard }
    It 'Restart pe CARD-03: Kernel-Power 41 din 15.12 (in afara ultimelor 24 h) nu este cerut si nu apare' {
        $r = Get-ItaColRestart -De ([datetime]'2026-12-16T12:00:00')
        $p41 = @($r.Evenimente | Where-Object Id -eq 41)
        $p41.Count | Should -Be 1
        $p41[0].Time | Should -Be ([datetime]'2026-12-17T11:02:44')
        $r.Acum.UptimeOre | Should -BeGreaterThan 0
        $r.Acum.RestartInAsteptare | Should -BeTrue
    }
    It 'cu fereastra de 72 h apare si evenimentul vechi' {
        @((Get-ItaColRestart -De ([datetime]'2026-12-14T12:00:00')).Evenimente | Where-Object Id -eq 41).Count | Should -Be 2
    }
}

Describe 'Colector care esueaza: o linie "indisponibil", nu un script cazut' {
    BeforeEach { $script:fx = $script:fxCard }
    It 'Security ilizibil -> Cont indisponibil, toti ceilalti colectori ok' {
        $p = @{ De = [datetime]'2026-12-16T12:00:00'; Max = 300; Config = $script:reguli; Detaliat = $false }
        $rez = @(Invoke-ItaColector -Colectori (Get-ItaColectorLista) -Parametri $p -BugetTotalSec 60 -Secvential)
        $rez.Count | Should -Be 12
        $cont = $rez | Where-Object Nume -eq 'Cont'
        $cont.Stare | Should -BeExactly 'indisponibil'
        $cont.Eroare | Should -Match 'nicio sursa disponibila.*unauthorized'
        @($rez | Where-Object { $_.Nume -ne 'Cont' -and $_.Stare -ne 'ok' }).Count | Should -Be 0
        $rap = ConvertTo-ItaRaport -Evenimente @($rez | ForEach-Object { $_.Evenimente }) -Acum @{} -Reguli $script:reguli -De $p.De -Pana $script:acumFix -Colectori $rez -Pc 'CARD-03' -DurataMs 1
        $text = Format-ItaText -Raport $rap
        ($text -join "`n") | Should -Match 'COLECTORI: 11/12 ok \| indisponibil: Cont \| Cont: nicio sursa disponibila'
        $rap.Cauze[0].Regula | Should -BeExactly 'PIERDERE-CURENT'
    }
    It 'o parte a colectorului esueaza (CIM disc) -> "partial", evenimentele raman' {
        Mock Get-CimInstance { throw 'RPC server unavailable' } -ParameterFilter { $ClassName -eq 'Win32_LogicalDisk' }
        $script:fx = $script:fxAti
        $rez = @(Invoke-ItaColector -Colectori @(@{ Nume = 'Disc'; Functie = 'Get-ItaColDisc'; BugetSec = 8 }) -Parametri @{ De = [datetime]'2026-12-16T12:00:00' } -Secvential)
        $rez[0].Stare | Should -BeExactly 'partial'
        $rez[0].Avertismente -join ' ' | Should -Match 'spatiu disc: RPC server unavailable'
        $rez[0].Numar | Should -Be 2
        # Subsolul spune si DE CE e partial (nu doar "partial: Disc").
        $rap = ConvertTo-ItaRaport -Evenimente @($rez[0].Evenimente) -Acum $rez[0].Acum -Reguli $script:reguli -De ([datetime]'2026-12-16T12:00:00') -Pana ([datetime]'2026-12-17T12:00:00') -Colectori $rez -Pc 'ATI-07' -DurataMs 1
        ((Format-ItaText -Raport $rap) -join "`n") | Should -Match 'COLECTORI: 0/1 ok \| partial: Disc \| Disc: spatiu disc: RPC server unavailable'
    }
}

Describe 'Bugetul de timp' {
    BeforeAll {
        function Get-ItaColTestLent { param($De) Start-Sleep -Seconds 6; [pscustomobject]@{ Evenimente = @(); Acum = @{ Lent = 1 } } }
        function Get-ItaColTestEroare { param($De) throw 'boom: WMI corupt' }
        function Get-ItaColTestOk { param($De) [pscustomobject]@{ Evenimente = @(); Acum = @{ Ok = 1 } } }
        function Get-ItaColTestAvertisment { param($De) Write-Error 'o sursa lipseste'; [pscustomobject]@{ Evenimente = @(); Acum = @{ Av = 1 } } }
    }
    It 'in paralel: colectorul lent e OPRIT la bugetul lui, cel cu exceptie e indisponibil, restul ok' {
        $lista = @(
            @{ Nume = 'Lent'; Functie = 'Get-ItaColTestLent'; BugetSec = 1 }
            @{ Nume = 'Eroare'; Functie = 'Get-ItaColTestEroare'; BugetSec = 5 }
            @{ Nume = 'Ok'; Functie = 'Get-ItaColTestOk'; BugetSec = 5 }
            @{ Nume = 'Avertisment'; Functie = 'Get-ItaColTestAvertisment'; BugetSec = 5 }
        )
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $rez = @(Invoke-ItaColector -Colectori $lista -Parametri @{ De = (Get-Date) } -BugetTotalSec 20)
        $sw.Stop()
        $sw.Elapsed.TotalSeconds | Should -BeLessThan 5
        ($rez | ForEach-Object { $_.Nume }) -join ',' | Should -BeExactly 'Lent,Eroare,Ok,Avertisment'
        $rez[0].Stare | Should -BeExactly 'oprit'
        $rez[0].Eroare | Should -Match 'depasit bugetul de 1 s'
        $rez[1].Stare | Should -BeExactly 'indisponibil'
        $rez[1].Eroare | Should -Match 'boom: WMI corupt'
        $rez[2].Stare | Should -BeExactly 'ok'
        $rez[2].Acum.Ok | Should -Be 1
        $rez[3].Stare | Should -BeExactly 'partial'
        $rez[3].Acum.Av | Should -Be 1
    }
    It 'secvential: dupa bugetul total, colectorii ramasi sunt raportati "oprit", nu rulati' {
        $lista = @(
            @{ Nume = 'Lent'; Functie = 'Get-ItaColTestLent'; BugetSec = 10 }
            @{ Nume = 'Ok'; Functie = 'Get-ItaColTestOk'; BugetSec = 5 }
        )
        Mock Get-ItaColTestLent { Start-Sleep -Milliseconds 1300; [pscustomobject]@{ Evenimente = @(); Acum = @{} } }
        $rez = @(Invoke-ItaColector -Colectori $lista -Parametri @{ De = (Get-Date) } -BugetTotalSec 1 -Secvential)
        $rez[0].Stare | Should -BeIn @('ok', 'lent')
        $rez[1].Stare | Should -BeExactly 'oprit'
        $rez[1].Eroare | Should -Match 'bugetul total'
    }
}

Describe 'Get-ItaRaport cap-coada (colectori reali, surse simulate)' {
    BeforeEach { $script:fx = $script:fxAti }
    It 'ATI-07: suspectul principal este update-ul KB5050000, raportul are toate sectiunile' {
        Mock Get-Date { $script:acumFix } -ParameterFilter { -not $Format }
        $rap = Get-ItaRaport -Ore 24 -Reguli $script:reguli -Secvential
        $rap.Cauze[0].Regula | Should -BeExactly 'REGRESIE-UPDATE'
        $rap.Cauze[0].Cheie | Should -BeExactly 'KB5050000'
        @($rap.Cauze | ForEach-Object { $_.Regula }) | Should -Contain 'DRIVER-IMPRIMANTA'
        @($rap.Colectori | Where-Object { $_.Stare -ne 'ok' }).Count | Should -Be 0
        $rap.Utilizator | Should -BeExactly 'SPITAL\ana.pop'
        $t = @(Format-ItaText -Raport $rap -Detaliat)
        $t.Count | Should -BeLessOrEqual 60
        ($t -join "`n") | Should -Not -Match 'Ionescu'
    }
}

Describe 'Save-ItaRaport' {
    It 'scrie .json + .txt si pastreaza doar ultimele 20 de rapoarte' {
        $dir = Join-Path $TestDrive 'diag'
        $null = New-Item -ItemType Directory -Path $dir
        for ($i = 1; $i -le 25; $i++) {
            $n = 'diag-PC-VECHI-202001{0:D2}-080000' -f $i
            Set-Content -LiteralPath (Join-Path $dir "$n.json") -Value '{}'
            Set-Content -LiteralPath (Join-Path $dir "$n.txt") -Value 'x'
        }
        $rap = ConvertTo-ItaRaport -Evenimente @() -Acum @{} -Reguli $script:reguli -De $script:acumFix.AddHours(-1) -Pana $script:acumFix -Colectori @() -Pc 'ATI-07' -DurataMs 1
        $f = Save-ItaRaport -Raport $rap -Dosar $dir -Text @('linia 1') -Pastreaza 20
        Test-Path -LiteralPath $f | Should -BeTrue
        @(Get-ChildItem -LiteralPath $dir -Filter '*.json').Count | Should -Be 20
        @(Get-ChildItem -LiteralPath $dir -Filter '*.txt').Count | Should -Be 20
        # cele mai vechi 6 (din 26) au fost sterse, raportul nou ramane chiar daca numele PC-ului difera
        @(Get-ChildItem -LiteralPath $dir -Filter 'diag-PC-VECHI-2020010[1-6]*').Count | Should -Be 0
        @(Get-ChildItem -LiteralPath $dir -Filter 'diag-PC-VECHI-20200107*').Count | Should -Be 2
        Set-Content -LiteralPath (Join-Path $dir 'nu-e-raport.json') -Value '{}'
        $null = Save-ItaRaport -Raport $rap -Dosar $dir -Pastreaza 20
        Test-Path -LiteralPath (Join-Path $dir 'nu-e-raport.json') | Should -BeTrue
        (Get-Content -LiteralPath $f -Raw | ConvertFrom-Json).Pc | Should -BeExactly 'ATI-07'
    }
}
