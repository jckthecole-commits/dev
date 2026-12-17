# Pester 5: modelul comun - redactarea datelor (Protect-ItaText), ASCII, numere, deduplicare.

BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    . (Join-Path (Join-Path $root 'lib') 'Ita.Model.ps1')
    . (Join-Path (Join-Path $root 'lib') 'Ita.Rules.ps1')
}

Describe 'Protect-ItaText: cazuri reale de date de pacient' {
    It '<Nume>' -ForEach @(
        @{ Nume = 'document pe Desktop'; In = 'C:\Users\x\Desktop\Pacient Ionescu.pdf'; Out = '<fisier .pdf>' }
        @{ Nume = 'cale cu spatii in mijlocul frazei'; In = 'Eroare la deschiderea C:\Users\maria.pop\Documents\Internari 2026\Pacient Ionescu Maria.docx in Word'; Out = 'Eroare la deschiderea <fisier .docx> in Word' }
        @{ Nume = 'UNC: pastreaza serverul si share-ul'; In = '\\srv-fs01\date\Pacienti\Popescu Ion\analize.pdf'; Out = '\\srv-fs01\date\<fisier .pdf>' }
        @{ Nume = 'UNC folder cu nume de pacient'; In = '\\srv-fs01\date\Pacienti\Popescu Ion'; Out = '\\srv-fs01\date\<cale>' }
        @{ Nume = 'doua cai UNC pe acelasi rand'; In = 'copiat \\srv-fs01\date\Fisa Ionescu.pdf in \\srv-fs02\arhiva\2026\Analize Pop.docx azi'; Out = 'copiat \\srv-fs01\date\<fisier .pdf> in \\srv-fs02\arhiva\<fisier .docx> azi' }
        @{ Nume = 'email'; In = 'trimis de dr.ionescu@spital-judetean.ro azi'; Out = 'trimis de <email> azi' }
        @{ Nume = 'CNP barbat'; In = 'CNP 1850101123456 pacient'; Out = 'CNP <CNP> pacient' }
        @{ Nume = 'CNP femeie lipit de punctuatie'; In = 'cnp:2960523400011;'; Out = 'cnp:<CNP>;' }
        @{ Nume = '14 cifre nu e CNP'; In = 'cod 12345678901234 nu e CNP'; Out = 'cod 12345678901234 nu e CNP' }
        @{ Nume = '13 cifre care incep cu 0 nu e CNP'; In = 'tranzactie 0850101123456'; Out = 'tranzactie 0850101123456' }
        @{ Nume = 'titlu de fereastra Word'; In = 'Microsoft Word - Fisa pacient Ionescu Maria.docx'; Out = 'Microsoft Word - <fisier .docx>' }
        @{ Nume = 'nume de document intre ghilimele'; In = 'Document "Bilet externare Popescu.pdf" nu s-a tiparit'; Out = 'Document "<fisier .pdf>" nu s-a tiparit' }
        @{ Nume = 'imagine scanata pe alt disc'; In = 'D:\Scanari\Ionescu Maria - RMN.jpg'; Out = '<fisier .jpg>' }
        @{ Nume = 'cale de volum din kernel'; In = '\Device\HarddiskVolume3\Users\ana.pop\Desktop\Raport garda.xlsx'; Out = '<fisier .xlsx>' }
        @{ Nume = 'document chiar si in C:\Windows'; In = 'C:\Windows\Temp\Pacient Ionescu.docx'; Out = '<fisier .docx>' }
        @{ Nume = 'executabil din profilul utilizatorului'; In = 'C:\Users\ana.pop\AppData\Local\Temp\setup.exe'; Out = '<cale>\setup.exe' }
        @{ Nume = 'folder de utilizator fara extensie'; In = 'C:\Users\ana.pop\Documents\Internari'; Out = '<cale>' }
        @{ Nume = 'URL cu id de pacient'; In = 'https://portal.spital.ro/pacienti/1850101123456/fisa'; Out = 'https://portal.spital.ro/<...>' }
    ) {
        Protect-ItaText $In | Should -BeExactly $Out
    }

    It 'lasa neschimbat textul util la diagnostic: <In>' -ForEach @(
        @{ In = 'C:\Windows\System32\spool\DRIVERS\x64\3\hpcui6.dll' }
        @{ In = 'C:\Program Files\Microsoft Office\root\Office16\EXCEL.EXE' }
        @{ In = 'KB5050000 instalat; IP 10.20.30.41; \\srv-print01\HP-ATI-2' }
        @{ In = 'C:\ProgramData\ITAjutor\diagnostic' }
        @{ In = 'Serviciul Print Spooler s-a oprit neasteptat (de 2 ori)' }
    ) {
        Protect-ItaText $In | Should -BeExactly $In
    }

    It 'este idempotenta' {
        $texte = @('C:\Users\x\Desktop\Pacient Ionescu.pdf', 'https://portal.spital.ro/pacienti/1/fisa', '\\srv\share\a\b.docx', 'CNP 1850101123456', 'Fisa Ionescu.docx')
        foreach ($t in $texte) { $o = Protect-ItaText $t; Protect-ItaText $o | Should -BeExactly $o }
    }

    It 'accepta $null si sir gol' {
        Protect-ItaText $null | Should -BeExactly ''
        Protect-ItaText '' | Should -BeExactly ''
    }

    It 'Protect-ItaValoare redacteaza recursiv si pastreaza structura' {
        $o = Protect-ItaValoare @{ A = 'C:\Users\x\Pacient Ionescu.pdf'; L = @('mail ion@spital.ro', 'ok'); N = 5; D = [datetime]'2026-12-17T09:05:00' }
        $o.A | Should -BeExactly '<fisier .pdf>'
        $o.L[0] | Should -BeExactly 'mail <email>'
        $o.L.Count | Should -Be 2
        $o.N | Should -Be 5
        $o.D | Should -BeExactly '2026-12-17T09:05:00'
    }
}

Describe 'ConvertTo-ItaAscii' {
    It 'scoate diacriticele romanesti (si cele vechi cu sedila)' {
        $t = -join ([char[]](0x0103, 0x00E2, 0x00EE, 0x0219, 0x021B, 0x0102, 0x00C2, 0x00CE, 0x0218, 0x021A, 0x015F, 0x0163))
        ConvertTo-ItaAscii $t | Should -BeExactly 'aaistAAISTst'
    }
    It 'inlocuieste ghilimele/liniute tipografice si orice alt caracter non-ASCII' {
        $t = 'a' + [char]0x2013 + 'b ' + [char]0x201E + 'c' + [char]0x201D + ' ' + [char]0x4E2D
        ConvertTo-ItaAscii $t | Should -BeExactly 'a-b "c" ?'
    }
}

Describe 'Numere si coduri' {
    It 'ConvertTo-ItaNumar intelege <In>' -ForEach @(
        @{ In = '0xC0000005'; Out = 3221225477 }
        @{ In = 'c0000005'; Out = 3221225477 }
        @{ In = '159'; Out = 159 }
        @{ In = 209; Out = 209 }
        @{ In = $true; Out = 1 }
    ) {
        ConvertTo-ItaNumar $In | Should -Be $Out
    }
    It 'Format-ItaHex scrie coduri NTSTATUS pe 8 cifre' {
        Format-ItaHex 'c0000005' | Should -BeExactly '0xC0000005'
        Format-ItaHex 159 | Should -BeExactly '0x0000009F'
    }
}

Describe 'Merge-ItaEveniment: deduplicare' {
    BeforeAll {
        $baza = [datetime]'2026-12-17T09:12:00'
        $script:ev = @(for ($i = 0; $i -lt 200; $i++) {
                ConvertTo-ItaEvent -Time $baza.AddSeconds($i * 44) -Category 'Servicii' -Severity 'Error' -Provider 'Service Control Manager' -Id 7031 -Summary "Serviciul Print Spooler s-a oprit neasteptat (de $($i + 1) ori)"
            })
        $script:ev += ConvertTo-ItaEvent -Time $baza.AddMinutes(5) -Category 'Servicii' -Severity 'Critical' -Provider 'Service Control Manager' -Id 7034 -Summary 'Serviciul X s-a oprit'
    }
    It '200 de evenimente identice (difera doar cifrele) devin o linie x200 cu prima si ultima ora' {
        $m = @(Merge-ItaEveniment -Evenimente $script:ev)
        $m.Count | Should -Be 2
        $g = $m | Where-Object Id -eq 7031
        $g.Count | Should -Be 200
        $g.First | Should -Be ([datetime]'2026-12-17T09:12:00')
        $g.Last | Should -Be ([datetime]'2026-12-17T09:12:00').AddSeconds(199 * 44)
        $linie = @(Format-ItaDovada -Evenimente @($g) -Referinta ([datetime]'2026-12-17T12:00:00'))[0]
        $linie | Should -BeExactly '09:12-11:37 Service Control Manager 7031 x200: Serviciul Print Spooler s-a oprit neasteptat (de 200 ori)'
    }
    It 'nu uneste evenimente cu Id diferit si pastreaza severitatea maxima' {
        $a = ConvertTo-ItaEvent -Time ([datetime]'2026-12-17T08:00:00') -Category 'Disc' -Severity 'Warn' -Provider 'disk' -Id 153 -Summary 'Operatie de disc reincercata'
        $b = ConvertTo-ItaEvent -Time ([datetime]'2026-12-17T08:05:00') -Category 'Disc' -Severity 'Error' -Provider 'disk' -Id 153 -Summary 'Operatie de disc reincercata'
        $c = ConvertTo-ItaEvent -Time ([datetime]'2026-12-17T08:06:00') -Category 'Disc' -Severity 'Error' -Provider 'disk' -Id 7 -Summary 'Operatie de disc reincercata'
        $m = @(Merge-ItaEveniment -Evenimente @($a, $b, $c))
        $m.Count | Should -Be 2
        ($m | Where-Object Id -eq 153).Severity | Should -BeExactly 'Error'
    }
    It 'nu modifica evenimentele originale' {
        $null = Merge-ItaEveniment -Evenimente $script:ev
        $script:ev[0].Count | Should -Be 1
    }
    It 'ConvertTo-ItaEvent redacteaza Summary si campurile text, scurteaza la 160 caractere' {
        $e = ConvertTo-ItaEvent -Time (Get-Date) -Category 'Imprimare' -Summary ('Tiparire esuata C:\Users\a\Fisa Ionescu.docx ' + ('x' * 300)) -Campuri @{ Doc = 'Fisa Ionescu.docx'; Nr = 3 }
        $e.Summary | Should -Not -Match 'Ionescu'
        $e.Summary.Length | Should -BeLessOrEqual 160
        $e.Campuri.Doc | Should -BeExactly '<fisier .docx>'
        $e.Campuri.Nr | Should -Be 3
    }
}
