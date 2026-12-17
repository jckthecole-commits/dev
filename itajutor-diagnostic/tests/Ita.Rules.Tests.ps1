# Pester 5: motorul de reguli. Fiecare regula din rules/ItaReguli.psd1 are scenarii pozitive si negative
# in tests/fixtures/reguli/<ID>.json (evenimente brute ca de la Get-WinEvent + FOTOGRAFIE ACUM).

BeforeDiscovery {
    $root = Split-Path -Parent $PSScriptRoot
    $dir = Join-Path (Join-Path (Join-Path $root 'tests') 'fixtures') 'reguli'
    $scenarii = foreach ($f in Get-ChildItem -LiteralPath $dir -Filter '*.json') {
        $j = Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json
        $i = 0
        foreach ($c in @($j.Cazuri)) {
            @{ Fisier = $f.FullName; Regula = [string]$j.Regula; Index = $i; Nume = [string]$c.Nume; Asteptat = [bool]$c.Asteptat }
            $i++
        }
    }
    $idReguli = @((Import-PowerShellDataFile -Path (Join-Path (Join-Path $root 'rules') 'ItaReguli.psd1')).Reguli | ForEach-Object { @{ Id = $_.Id } })
}

BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    foreach ($f in 'Ita.Model.ps1', 'Ita.Normalize.ps1', 'Ita.Rules.ps1') { . (Join-Path (Join-Path $root 'lib') $f) }
    . (Join-Path (Join-Path $root 'tools') 'ItaFixture.ps1')
    $script:reguli = Import-ItaReguli -Cale (Join-Path (Join-Path $root 'rules') 'ItaReguli.psd1')
    $script:baza = Join-Path (Join-Path (Join-Path $root 'tests') 'fixtures') 'acum-sanatos.json'
    $script:dirReguli = Join-Path (Join-Path (Join-Path $root 'tests') 'fixtures') 'reguli'
    $script:pana = [datetime]'2026-12-17T12:00:00'
    $script:acumSanatos = ConvertTo-ItaHashtable (Get-Content -LiteralPath $script:baza -Raw | ConvertFrom-Json)
    function ConvertTo-TestEv {
        param([string]$T, [string]$Cat, [string]$Sev = 'Error', [string]$Prov = 'Test', [int]$Id = 1, [string]$Sum = 'test', [hashtable]$Campuri = @{})
        ConvertTo-ItaEvent -Time ([datetime]$T) -Category $Cat -Severity $Sev -Provider $Prov -Id $Id -Summary $Sum -Campuri $Campuri
    }
}

Describe 'Scenarii pe reguli (fixture-uri)' {
    It '<Regula>: <Nume> -> declansata = <Asteptat>' -ForEach $scenarii {
        $r = Invoke-ItaScenariu -Cale $Fisier -Index $Index -Reguli $script:reguli -Baza $script:baza
        $gasita = @($r.Cauze | Where-Object { $_.Regula -eq $Regula })
        ($gasita.Count -gt 0) | Should -Be $Asteptat -Because ('cauze gasite: ' + (($r.Cauze | ForEach-Object { $_.Regula }) -join ', '))
        if ($Asteptat) {
            $gasita[0].Verdict | Should -Not -BeNullOrEmpty
            $gasita[0].Actiune | Should -Not -BeNullOrEmpty
            $gasita[0].Dovezi.Count | Should -BeGreaterThan 0
            $gasita[0].Verdict + $gasita[0].Actiune | Should -Not -Match '\{\w+\}' -Because 'toate sabloanele trebuie completate'
            if ($null -ne $r.Caz.Cheie) { $gasita[0].Cheie | Should -BeExactly $r.Caz.Cheie }
        }
    }
}

Describe 'Acoperire: fiecare regula are scenarii pozitive SI negative' {
    It '<Id>' -ForEach $idReguli {
        $f = Join-Path $script:dirReguli ($Id + '.json')
        Test-Path -LiteralPath $f | Should -BeTrue -Because "lipseste fixture-ul $f"
        $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json
        $j.Regula | Should -BeExactly $Id
        @($j.Cazuri | Where-Object { $_.Asteptat }).Count | Should -BeGreaterThan 0
        @($j.Cazuri | Where-Object { -not $_.Asteptat }).Count | Should -BeGreaterThan 0
    }
}

Describe 'Rezultatul fara reguli declansate' {
    It 'nimic in jurnale -> NIMIC-ANORMAL, scor 0, verdict clar si verificari fizice' {
        $c = @(Invoke-ItaReguli -Evenimente @() -Acum $script:acumSanatos -Reguli $script:reguli -De $script:pana.AddHours(-24) -Pana $script:pana)
        $c.Count | Should -Be 1
        $c[0].Regula | Should -BeExactly 'NIMIC-ANORMAL'
        $c[0].Scor | Should -Be 0
        $c[0].Verdict | Should -Match 'Nimic anormal in jurnale'
        $c[0].Actiune | Should -Match 'Verifica fizic'
    }
    It 'doar informari -> tot NIMIC-ANORMAL' {
        $ev = @(ConvertTo-TestEv -T '2026-12-17T08:00:00' -Cat 'Restart' -Sev 'Info' -Prov 'EventLog' -Id 6005 -Sum 'Windows a pornit')
        (Invoke-ItaReguli -Evenimente $ev -Acum $script:acumSanatos -Reguli $script:reguli -De $script:pana.AddHours(-24) -Pana $script:pana).Regula | Should -BeExactly 'NIMIC-ANORMAL'
    }
    It 'erori fara tipar -> FARA-TIPAR cu numarul de erori si dovezi (nu le ascunde)' {
        $ev = @(
            ConvertTo-TestEv -T '2026-12-17T08:00:00' -Cat 'Aplicatii' -Prov 'Application Error' -Id 1000 -Sum 'Aplicatia X.exe a cazut'
            ConvertTo-TestEv -T '2026-12-17T09:00:00' -Cat 'Servicii' -Prov 'Service Control Manager' -Id 7000 -Sum 'Serviciul Y nu a putut porni'
        )
        $c = @(Invoke-ItaReguli -Evenimente $ev -Acum $script:acumSanatos -Reguli $script:reguli -De $script:pana.AddHours(-24) -Pana $script:pana)
        $c[0].Regula | Should -BeExactly 'FARA-TIPAR'
        $c[0].Verdict | Should -Match '\(2\)'
        $c[0].Dovezi.Count | Should -Be 2
    }
}

Describe 'Ordine, fereastra de timp, sabloane' {
    It 'sorteaza cauzele dupa scor (TOP: cel mai mare primul)' {
        $acum = $script:acumSanatos.Clone()
        $acum.RestartInAsteptare = $true
        $acum.DiscSistemLiberProcent = 4
        $acum.CpuProcent = 99
        $c = @(Invoke-ItaReguli -Evenimente @() -Acum $acum -Reguli $script:reguli -De $script:pana.AddHours(-24) -Pana $script:pana)
        ($c | ForEach-Object { $_.Regula }) -join ',' | Should -BeExactly 'DISC-PLIN,RESURSE,RESTART-IN-ASTEPTARE'
    }
    It 'ignora evenimentele din afara ferestrei (de ambele parti)' {
        $ev = @(
            ConvertTo-TestEv -T '2026-12-16T11:59:00' -Cat 'Retea' -Prov 'Tcpip' -Id 4199 -Campuri @{ Ip = '10.0.0.1' }
            ConvertTo-TestEv -T '2026-12-17T12:01:00' -Cat 'Retea' -Prov 'Tcpip' -Id 4199 -Campuri @{ Ip = '10.0.0.1' }
        )
        $c = @(Invoke-ItaReguli -Evenimente $ev -Acum $script:acumSanatos -Reguli $script:reguli -De $script:pana.AddHours(-24) -Pana $script:pana)
        $c.Regula | Should -Not -Contain 'CONFLICT-IP'
        $ev += ConvertTo-TestEv -T '2026-12-16T12:00:00' -Cat 'Retea' -Prov 'Tcpip' -Id 4199 -Campuri @{ Ip = '10.0.0.1' }
        (Invoke-ItaReguli -Evenimente $ev -Acum $script:acumSanatos -Reguli $script:reguli -De $script:pana.AddHours(-24) -Pana $script:pana).Regula | Should -Contain 'CONFLICT-IP'
    }
    It 'sablonul ia valoarea din dovezi inaintea FOTOGRAFIEI (contul blocat, nu utilizatorul logat)' {
        $acum = $script:acumSanatos.Clone()
        $acum.Utilizator = 'SPITAL\alt.utilizator'
        $ev = @(for ($i = 0; $i -lt 5; $i++) { ConvertTo-TestEv -T ('2026-12-17T07:5{0}:00' -f $i) -Cat 'Cont' -Sev 'Warn' -Prov 'Microsoft-Windows-Security-Auditing' -Id 4625 -Campuri @{ Utilizator = 'SPITAL\ana.pop'; Blocat = ($i -eq 4) } })
        $c = @(Invoke-ItaReguli -Evenimente $ev -Acum $acum -Reguli $script:reguli -De $script:pana.AddHours(-24) -Pana $script:pana) | Where-Object Regula -eq 'CONT-BLOCAT'
        $c.Cheie | Should -BeExactly 'SPITAL\ana.pop'
        $c.Verdict | Should -Match 'ana\.pop'
        $c.Verdict | Should -Not -Match 'alt\.utilizator'
    }
    It 'o cheie necunoscuta nu leaga PC-uri in flota (? -> gol)' {
        $acum = $script:acumSanatos.Clone()
        $acum.ImprimanteOffline = @('HP-1')
        $acum.CoziBlocate = @()
        $r = @{ NimicGasit = $script:reguli.NimicGasit; FaraTipar = $script:reguli.FaraTipar; Reguli = @(@{ Id = 'T'; Scor = 10; Conditii = @(@{ Acum = 'ImprimanteOffline'; Peste = 0 }); Verdict = 'v'; Actiune = 'a'; Cheie = '{CampInexistent}' }) }
        (Invoke-ItaReguli -Evenimente @() -Acum $acum -Reguli $r -De $script:pana.AddHours(-1) -Pana $script:pana).Cheie | Should -BeExactly ''
    }
}

Describe 'Import-ItaReguli: validarea fisierului de reguli' {
    It 'fisierul livrat este valid si are toate regulile obligatorii' {
        $ids = @($script:reguli.Reguli | ForEach-Object { $_.Id })
        foreach ($id in 'PIERDERE-CURENT', 'APLICATIE-INSTABILA', 'DRIVER-IMPRIMANTA', 'CONFLICT-IP', 'DISC-DEFECT', 'REGRESIE-UPDATE', 'CONT-BLOCAT', 'ORA-SARITA', 'USB-SUSPECT') { $ids | Should -Contain $id }
        $script:reguli.NimicGasit.Regula | Should -BeExactly 'NIMIC-ANORMAL'
    }
    It 'respinge o regula gresita si spune exact ce e gresit' {
        $f = Join-Path $TestDrive 'gresit.psd1'
        Set-Content -LiteralPath $f -Encoding ASCII -Value @'
@{
    NimicGasit = @{ Regula = 'NIMIC-ANORMAL'; Scor = 0; Verdict = 'v'; Actiune = 'a' }
    FaraTipar = @{ Regula = 'FARA-TIPAR'; Scor = 20; Verdict = 'v'; Actiune = 'a' }
    Reguli = @(
        @{ Id = 'A'; Scor = 150; Conditii = @(@{ Evenimente = @{ Categorie = 'Disc' }; Cu = @{ Id = 1 } }); Verdict = 'v'; Actiune = 'a' }
        @{ Id = 'A'; Scor = 10; Conditii = @(@{ Evenimente = @{ Culoare = 'rosu' } }); Verdict = 'v'; Actiune = 'a'; Prioritate = 1 }
    )
}
'@
        { Import-ItaReguli -Cale $f } | Should -Throw
        try { Import-ItaReguli -Cale $f } catch { $msg = $_.Exception.Message }
        $msg | Should -Match 'Scor'
        $msg | Should -Match 'InainteMinute'
        $msg | Should -Match 'Culoare'
        $msg | Should -Match 'Prioritate'
        $msg | Should -Match 'duplicat|unic'
    }
}
