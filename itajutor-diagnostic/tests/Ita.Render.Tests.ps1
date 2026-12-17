# Pester 5: renderere (Text <= 60 linii, Json complet, OneLine) si confidentialitatea iesirii.

BeforeDiscovery {
    $fixtureuri = @(
        @{ Fisier = 'pc-ati-07.json'; Regula = 'REGRESIE-UPDATE' }
        @{ Fisier = 'pc-card-03.json'; Regula = 'PIERDERE-CURENT' }
        @{ Fisier = 'pc-lab-02-sanatos.json'; Regula = 'NIMIC-ANORMAL' }
    )
}

BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    foreach ($f in 'Ita.Model.ps1', 'Ita.Normalize.ps1', 'Ita.Collectors.ps1', 'Ita.Rules.ps1', 'Ita.Engine.ps1', 'Ita.Render.ps1') { . (Join-Path (Join-Path $root 'lib') $f) }
    . (Join-Path (Join-Path $root 'tools') 'ItaFixture.ps1')
    $script:dir = Join-Path (Join-Path (Join-Path $root 'tests') 'fixtures') 'evenimente'
    $script:reguli = Import-ItaReguli -Cale (Join-Path (Join-Path $root 'rules') 'ItaReguli.psd1')
    function Test-DoarAscii { param([string]$Text) -not [regex]::IsMatch($Text, '[^\x09\x0A\x0D\x20-\x7E]') }
}

Describe 'Format-ItaText pe <Fisier>' -ForEach $fixtureuri {
    BeforeAll {
        $script:rap = Get-ItaRaportDinFixture -Cale (Join-Path $script:dir $Fisier) -Reguli $script:reguli
        $script:rapD = Get-ItaRaportDinFixture -Cale (Join-Path $script:dir $Fisier) -Reguli $script:reguli -Detaliat
    }
    It 'cauza principala: <Regula>' {
        $script:rap.Cauze[0].Regula | Should -BeExactly $Regula
    }
    It 'maxim 60 de linii, maxim 150 de caractere, doar ASCII (normal si -Detaliat)' {
        foreach ($t in @((Format-ItaText -Raport $script:rap), (Format-ItaText -Raport $script:rapD -Detaliat))) {
            @($t).Count | Should -BeLessOrEqual 60
            foreach ($l in $t) {
                $l.Length | Should -BeLessOrEqual 150
                Test-DoarAscii $l | Should -BeTrue -Because "linia '$l'"
            }
        }
    }
    It 'ordinea sectiunilor: VERDICT, FOTOGRAFIE ACUM, CRONOLOGIE, COLECTORI' {
        $t = @(Format-ItaText -Raport $script:rap)
        $t[0] | Should -Match '^ITAjutor Diagnostic .* \| PC '
        $iv = [array]::FindIndex([string[]]$t, [Predicate[string]] { param($x) $x -like '=== VERDICT*' })
        $if = [array]::FindIndex([string[]]$t, [Predicate[string]] { param($x) $x -like '=== FOTOGRAFIE ACUM*' })
        $ic = [array]::FindIndex([string[]]$t, [Predicate[string]] { param($x) $x -like '=== CRONOLOGIE*' })
        $iv | Should -Be 1
        $if | Should -BeGreaterThan $iv
        $ic | Should -BeGreaterThan $if
        $t[-1] | Should -Match '^COLECTORI: '
    }
    It 'fiecare cauza din TOP are dovezi si ACTIUNE' {
        $t = (Format-ItaText -Raport $script:rap) -join "`n"
        $n = [Math]::Min(3, @($script:rap.Cauze).Count)
        ([regex]::Matches($t, '(?m)^\d\. \[\d+\] ')).Count | Should -Be $n
        ([regex]::Matches($t, '(?m)^   ACTIUNE: ')).Count | Should -Be $n
        ([regex]::Matches($t, '(?m)^   dovada : ')).Count | Should -BeGreaterOrEqual $n
    }
    It '-Detaliat afiseaza timpii colectorilor' {
        ((Format-ItaText -Raport $script:rapD -Detaliat) -join "`n") | Should -Match 'TIMPI \(ms\): Cont \d+'
        ((Format-ItaText -Raport $script:rap) -join "`n") | Should -Not -Match 'TIMPI'
    }
    It 'OneLine: un rand, 9 campuri separate de " | "' {
        $o = @(Format-ItaOneLine -Raport $script:rap)
        $o.Count | Should -Be 1
        $p = $o[0] -split ' \| '
        $p.Count | Should -Be 9
        $p[0] | Should -BeExactly 'ITAJUTOR'
        $p[6] | Should -BeExactly $Regula
        Test-DoarAscii $o[0] | Should -BeTrue
    }
    It 'Json: valid, complet si ASCII' {
        $j = Format-ItaJson -Raport $script:rapD
        Test-DoarAscii $j | Should -BeTrue
        $o = $j | ConvertFrom-Json
        $o.Instrument | Should -BeExactly 'ITAjutor Diagnostic'
        @($o.Cauze).Count | Should -Be @($script:rapD.Cauze).Count
        @($o.Colectori).Count | Should -Be 12
        $o.Acum | Should -Not -BeNullOrEmpty
    }
}

Describe 'Confidentialitate in iesire (ATI-07 contine un nume de document cu nume de pacient)' {
    BeforeAll {
        $script:rapD = Get-ItaRaportDinFixture -Cale (Join-Path $script:dir 'pc-ati-07.json') -Reguli $script:reguli -Detaliat
        $script:tot = @((Format-ItaText -Raport $script:rapD -Detaliat), (Format-ItaJson -Raport $script:rapD), (Format-ItaOneLine -Raport $script:rapD)) -join "`n"
    }
    It 'fixture-ul chiar contine datele sensibile (altfel testul nu dovedeste nimic)' {
        (Get-Content -LiteralPath (Join-Path $script:dir 'pc-ati-07.json') -Raw) | Should -Match 'Fisa pacient Ionescu Maria\.docx'
    }
    It 'niciun nume de pacient/document in Text, Json (cu Raw) sau OneLine' {
        $script:tot | Should -Not -Match 'Ionescu'
        $script:tot | Should -Not -Match 'Fisa pacient'
        $script:tot | Should -Not -Match '(?i)\.docx'
    }
    It 'mesajul brut al evenimentelor de imprimare nu este pastrat nici cu -Detaliat' {
        $p = @($script:rapD.Evenimente | Where-Object { $_.Category -eq 'Imprimare' })
        $p.Count | Should -BeGreaterThan 0
        foreach ($e in $p) { $e.Raw | Should -Match 'mesaj omis' }
    }
    It 'Raw apare in Json doar cu -Detaliat' {
        $rap = Get-ItaRaportDinFixture -Cale (Join-Path $script:dir 'pc-ati-07.json') -Reguli $script:reguli
        @($rap.Evenimente | Where-Object { $_.Raw }).Count | Should -Be 0
        @($script:rapD.Evenimente | Where-Object { $_.Raw }).Count | Should -BeGreaterThan 0
    }
}

Describe 'Limite si cazuri speciale' {
    It '500 de evenimente diferite: tot 60 de linii, cronologia arata cele mai grave' {
        $ev = @(for ($i = 0; $i -lt 500; $i++) {
                $sev = 'Info'
                if ($i % 50 -eq 0) { $sev = 'Critical' }
                ConvertTo-ItaEvent -Time ([datetime]'2026-12-17T00:00:00').AddMinutes($i * 2) -Category 'Aplicatii' -Severity $sev -Provider ('Prov' + $i) -Id $i -Summary ('eveniment {0}' -f $i)
            })
        $rap = ConvertTo-ItaRaport -Evenimente $ev -Acum @{} -Reguli $script:reguli -De ([datetime]'2026-12-16T12:00:00') -Pana ([datetime]'2026-12-17T23:59:00') -Colectori @() -Pc 'TEST-01' -DurataMs 1
        $t = @(Format-ItaText -Raport $rap)
        $t.Count | Should -BeLessOrEqual 60
        ($t -join "`n") | Should -Match 'afisate cele mai grave'
        @($t | Where-Object { $_ -match ' CRIT ' }).Count | Should -Be 10
    }
    It 'evenimentele repetate apar o singura data cu xN (CARD-03: GPO 1129 x2)' {
        $rap = Get-ItaRaportDinFixture -Cale (Join-Path $script:dir 'pc-card-03.json') -Reguli $script:reguli
        $l = @(Format-ItaText -Raport $rap | Where-Object { $_ -match 'GroupPolicy 1129' })
        @($l | Where-Object { $_ -match '^ \d' }).Count | Should -Be 1
        $l[-1] | Should -Match '1129 x2:'
    }
    It 'FOTOGRAFIE: gateway fara ping dar cu DNS functional si ora fara decalaj masurat sunt explicate' {
        $acum = @{ Ip = '10.1.0.15'; Gateway = '10.1.0.1'; GatewayRaspunde = $false; DnsRaspunde = $true; SursaOra = 'VM IC Time Synchronization Provider' }
        $rap = ConvertTo-ItaRaport -Evenimente @() -Acum $acum -Reguli $script:reguli -De ([datetime]'2026-12-17T00:00:00') -Pana ([datetime]'2026-12-17T12:00:00') -Colectori @() -Pc 'ATI-07' -DurataMs 1
        $t = (Format-ItaText -Raport $rap) -join "`n"
        $t | Should -Match 'gateway 10\.1\.0\.1 fara raspuns la ping \(DNS merge: ping blocat\?\)'
        $t | Should -Match 'Ora: decalaj netestat \(sursa: VM IC Time Synchronization Provider\)'
        $t | Should -Not -Match 'n/a s'
    }
    It 'OneLine nu poate fi rupt de un "|" sau de un rand nou in verdict' {
        $rap = ConvertTo-ItaRaport -Evenimente @() -Acum @{ Utilizator = "SPITAL\a|b" } -Reguli $script:reguli -De ([datetime]'2026-12-17T00:00:00') -Pana ([datetime]'2026-12-17T12:00:00') -Colectori @() -Pc 'PC|X' -DurataMs 1
        $rap.Cauze[0].Verdict = "rand1`nrand2 | x"
        $o = Format-ItaOneLine -Raport $rap
        @($o -split "`n").Count | Should -Be 1
        ($o -split ' \| ').Count | Should -Be 9
    }
}
