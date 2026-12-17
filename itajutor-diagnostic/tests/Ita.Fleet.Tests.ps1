# Pester 5: analiza de flota (Analyze-Fleet.ps1 + lib/Ita.Fleet.ps1).

BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    foreach ($f in 'Ita.Model.ps1', 'Ita.Normalize.ps1', 'Ita.Collectors.ps1', 'Ita.Rules.ps1', 'Ita.Engine.ps1', 'Ita.Render.ps1', 'Ita.Fleet.ps1') { . (Join-Path (Join-Path $root 'lib') $f) }
    . (Join-Path (Join-Path $root 'tools') 'ItaFixture.ps1')
    $fix = Join-Path (Join-Path $root 'tests') 'fixtures'
    $script:lipire = Join-Path (Join-Path $fix 'flota') 'lipire-meshcentral.txt'
    $script:script = Join-Path $root 'Analyze-Fleet.ps1'
    $script:reguli = Import-ItaReguli -Cale (Join-Path (Join-Path $root 'rules') 'ItaReguli.psd1')
    $script:citire = ConvertFrom-ItaFlota -Linii @(Get-Content -LiteralPath $script:lipire)
    $script:analiza = Get-ItaFlotaTipar -Pc $script:citire.Pc -Indicii (Get-ItaIndiciuFlota -Reguli $script:reguli)
    $script:dirEv = Join-Path $fix 'evenimente'
    function Format-Linie { param($Pc, $Regula, $Ora, $Cheie = '-', $Scor = 70) "ITAJUTOR | $Pc | SPITAL\u | $Scor | verdict $Regula | actiune | $Regula | $Ora | $Cheie" }
}

Describe 'Citirea textului lipit din MeshCentral' {
    It 'gaseste 15 PC-uri din 16 linii OneLine, ignora zgomotul si PC-urile offline' {
        $script:citire.Citite.OneLine | Should -Be 16
        $script:citire.Pc.Count | Should -Be 15
        @($script:citire.Pc | ForEach-Object { $_.Pc }) | Should -Not -Contain 'LAB-06'
    }
    It 'pentru un PC raportat de doua ori pastreaza ultimul rezultat' {
        ($script:citire.Pc | Where-Object Pc -eq 'ATI-03').Cauze[0].Regula | Should -BeExactly 'REGRESIE-UPDATE'
    }
    It 'citeste ora si cheia; "-" inseamna gol' {
        $p = $script:citire.Pc | Where-Object Pc -eq 'ATI-05'
        $p.Cauze[0].Ora | Should -Be ([datetime]'2026-12-17T09:02:00')
        $p.Cauze[0].Cheie | Should -BeExactly 'KB5050000'
        $p.Utilizator | Should -BeExactly ''
    }
    It 'citeste si documente Json (indentate, intre alte texte) si le prefera fata de OneLine' {
        $a = Get-ItaRaportDinFixture -Cale (Join-Path $script:dirEv 'pc-ati-07.json') -Reguli $script:reguli
        $b = Get-ItaRaportDinFixture -Cale (Join-Path $script:dirEv 'pc-card-03.json') -Reguli $script:reguli
        $text = @('--- ATI-07 ---') + @((Format-ItaJson -Raport $a) -split "`r?`n") + @('--- CARD-03 ---', 'zgomot {"x": 1}') + @((Format-ItaJson -Raport $b) -split "`r?`n") + @((Format-ItaOneLine -Raport $a))
        $c = ConvertFrom-ItaFlota -Linii $text
        $c.Citite.Json | Should -Be 2
        $c.Pc.Count | Should -Be 2
        $ati = $c.Pc | Where-Object Pc -eq 'ATI-07'
        $ati.Sursa | Should -BeExactly 'Json'
        @($ati.Cauze).Count | Should -Be @($a.Cauze).Count
        $ati.Cauze[0].Cheie | Should -BeExactly 'KB5050000'
    }
    It 'linii ITAJUTOR trunchiate sunt numarate ca invalide, nu ghicite' {
        $c = ConvertFrom-ItaFlota -Linii @('ITAJUTOR | PC-1 | x', (Format-Linie 'PC-2' 'DISC-PLIN' '-'))
        $c.Pc.Count | Should -Be 1
        $c.Citite.Invalide | Should -Be 1
    }
}

Describe 'Tipare in flota' {
    It 'cel mai mare tipar: acelasi update pe 5 PC-uri ATI, grupat in timp 08:40-09:02' {
        $t = $script:analiza.Tipare[0]
        $t.Tip | Should -BeExactly 'Cauza'
        $t.NrPc | Should -Be 5
        $t.Titlu | Should -BeExactly 'REGRESIE-UPDATE KB5050000'
        $t.Detalii | Should -Match 'grupate in timp: 5 PC in 2026-12-17 08:40-09:02'
        $t.Detalii | Should -Match 'sectii: ATI 5/5'
    }
    It 'pierdere de curent pe 3 PC-uri din aceeasi sectie, in 2 minute' {
        $t = $script:analiza.Tipare | Where-Object { $_.Titlu -eq 'PIERDERE-CURENT' }
        $t.NrPc | Should -Be 3
        $t.Detalii | Should -Match '11:02-11:04'
        $t.Indiciu | Should -Match 'UPS comun'
    }
    It 'acelasi server de imprimare prin reguli diferite si aceeasi imprimanta pe 2 PC-uri' {
        ($script:analiza.Tipare | Where-Object Tip -eq 'Server').Titlu | Should -BeExactly 'Acelasi server \\srv-print01'
        ($script:analiza.Tipare | Where-Object Tip -eq 'Server').NrPc | Should -Be 3
        $r = $script:analiza.Tipare | Where-Object Tip -eq 'Resursa'
        $r.Titlu | Should -BeExactly 'Aceeasi resursa \\srv-print01\HP-REC-1'
        @($r.Pc) | Should -Be @('RECEPTIE-01', 'RECEPTIE-02')
    }
    It 'cazurile izolate si PC-urile fara cauza raman separate' {
        @($script:analiza.Izolate | ForEach-Object { $_.Pc }) | Should -Be @('LAB-03')
        $toate = @($script:analiza.Tipare | ForEach-Object { $_.Pc })
        $toate | Should -Not -Contain 'LAB-02'
        $toate | Should -Not -Contain 'LAB-04'
    }
    It 'sumar pe sectii dupa prefixul numelui' {
        $s = $script:analiza.Sectii | Where-Object Sectie -eq 'LAB'
        $s.Total | Should -Be 4
        $s.CuCauza | Should -Be 2
    }
    It 'val de probleme DIFERITE pe mai multe PC-uri in acelasi interval' {
        $l = @(
            Format-Linie 'CHIR-01' 'RETEA-ACUM' '2026-12-17T10:01' '10.20.60.1'
            Format-Linie 'CHIR-02' 'UNITATI-RETEA' '2026-12-17T10:04' 'Z: \\srv-fs01\chir'
            Format-Linie 'CHIR-03' 'APLICATIE-INSTABILA' '2026-12-17T10:09' 'ATLASmed.exe'
            Format-Linie 'CHIR-04' 'DISC-PLIN' '2026-12-17T15:00'
        )
        $a = Get-ItaFlotaTipar -Pc (ConvertFrom-ItaFlota -Linii $l).Pc -FereastraMinute 15
        $v = $a.Tipare | Where-Object Tip -eq 'Timp'
        $v.NrPc | Should -Be 3
        $v.Titlu | Should -BeExactly 'Val de probleme in 2026-12-17 10:01-10:09'
        @($v.Pc) | Should -Not -Contain 'CHIR-04'
    }
    It 'MinimPc si SectieRegex sunt respectate' {
        $a = Get-ItaFlotaTipar -Pc $script:citire.Pc -MinimPc 4 -SectieRegex '^(?<s>[A-Z])'
        @($a.Tipare).Count | Should -Be 1
        $a.Tipare[0].Detalii | Should -Match 'sectii: A 5/5'
        @($a.Sectii | ForEach-Object { $_.Sectie }) -join ',' | Should -BeExactly 'A,C,L,R'
    }
}

Describe 'Analyze-Fleet.ps1' {
    It 'din fisier: raport text ASCII cu tiparele sortate dupa numarul de PC-uri' {
        $o = @(& $script:script -Cale $script:lipire)
        $o[0] | Should -Match '^ITAjutor Analiza flota \| 15 PC-uri \(16 OneLine, 0 Json\) \| 12 cu cauza identificata \| 2 fara cauza .* \| 1 cu eroare ITAjutor$'
        ($o -join "`n") | Should -Match '(?m)^1\. \[5 PC\] REGRESIE-UPDATE KB5050000$'
        ($o -join "`n") | Should -Match '(?m)^   Indiciu: aceeasi instalare'
        ($o -join "`n") | Should -Match 'LAB-04: EROARE ITAjutor'
        foreach ($l in $o) { [regex]::IsMatch($l, '[^\x20-\x7E]') | Should -BeFalse }
    }
    It 'din pipeline (Get-Clipboard | Analyze-Fleet.ps1)' {
        $o = @(Get-Content -LiteralPath $script:lipire -Raw | & $script:script)
        ($o -join "`n") | Should -Match '\[3 PC\] PIERDERE-CURENT'
    }
    It 'fara rezultate ITAjutor: mesaj clar' {
        $o = @('nimic util aici', 'Error: device offline' | & $script:script)
        $o[0] | Should -Match 'nu am gasit niciun rezultat ITAjutor'
    }
}
