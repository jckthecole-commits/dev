# Pester 5: normalizarea EventLogRecord -> model comun (indecsii din Properties, fara .Message localizat).

BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    foreach ($f in 'Ita.Model.ps1', 'Ita.Normalize.ps1') { . (Join-Path (Join-Path $root 'lib') $f) }
    . (Join-Path (Join-Path $root 'tools') 'ItaFixture.ps1')
    function ConvertFrom-TestEv {
        param([string]$Log = 'System', [string]$P, [int]$Id, [int]$L = 4, [object[]]$Props = @(), [string]$Msg = '', [hashtable]$Context = @{}, [switch]$Detaliat)
        $r = [pscustomobject]@{ T = '2026-12-17T10:00:00'; Log = $Log; P = $P; Id = $Id; L = $L; Props = $Props; Msg = $Msg } | ConvertTo-ItaFakeRecord
        ConvertFrom-ItaRecord -Record $r -Context $Context -Detaliat:$Detaliat
    }
}

Describe 'ConvertFrom-ItaRecord' {
    It 'Kernel-Power 41 cu BugcheckCode: categorie Restart, Critical, cod hex' {
        $e = ConvertFrom-TestEv -P 'Microsoft-Windows-Kernel-Power' -Id 41 -L 1 -Props @(209, 0, 0, 0, 0, $false, 0)
        $e.Category | Should -BeExactly 'Restart'
        $e.Severity | Should -BeExactly 'Critical'
        $e.Campuri.BugcheckCode | Should -Be 209
        $e.Campuri.BugcheckCod | Should -BeExactly '0x000000D1'
    }
    It 'User32 1074: procesul (fara cale) si utilizatorul care a cerut oprirea' {
        $e = ConvertFrom-TestEv -P 'User32' -Id 1074 -Props @('C:\Windows\System32\RuntimeBroker.exe (ATI-07)', 'ATI-07', 'Other (Planned)', '0x80000000', 'restart', '', 'SPITAL\ana.pop')
        $e.Campuri.Proces | Should -BeExactly 'RuntimeBroker.exe'
        $e.Campuri.Utilizator | Should -BeExactly 'SPITAL\ana.pop'
        $e.Summary | Should -Match 'restart'
    }
    It 'Application Error 1000 cu modul din spool\drivers: ModulImprimanta' {
        $p = @('EXCEL.EXE', '16.0', '0', 'hpcui6.dll', '6.1', '0', 'c0000005', '0', '0x1', '0x1', 'C:\Program Files\Microsoft Office\root\Office16\EXCEL.EXE', 'C:\Windows\System32\spool\DRIVERS\x64\3\hpcui6.dll')
        $e = ConvertFrom-TestEv -Log 'Application' -P 'Application Error' -Id 1000 -L 2 -Props $p
        $e.Campuri.App | Should -BeExactly 'EXCEL.EXE'
        $e.Campuri.Modul | Should -BeExactly 'hpcui6.dll'
        $e.Campuri.Cod | Should -BeExactly '0xC0000005'
        $e.Campuri.ModulImprimanta | Should -BeTrue
        $e.Summary | Should -Match 'driverul de imprimanta'
    }
    It 'Service Control Manager: numele afisat (localizat) -> numele serviciului din harta' {
        $e = ConvertFrom-TestEv -P 'Service Control Manager' -Id 7031 -L 2 -Props @('Derulator imprimare', '2', '60000', '1', 'x') -Context @{ ServiceMap = @{ 'Derulator imprimare' = 'Spooler' } }
        $e.Campuri.Serviciu | Should -BeExactly 'Spooler'
        $e.Campuri.ServiciuAfisat | Should -BeExactly 'Derulator imprimare'
        $e.Severity | Should -BeExactly 'Error'
    }
    It 'PrintService 372: imprimanta cunoscuta da, numele documentului NU' {
        $e = ConvertFrom-TestEv -Log 'Microsoft-Windows-PrintService/Admin' -P 'Microsoft-Windows-PrintService' -Id 372 -L 2 -Props @('Fisa pacient Ionescu Maria.docx', 'ana.pop', 'HP LaserJet ATI-1', '0x80070005') -Msg 'The document Fisa pacient Ionescu Maria.docx failed to print' -Context @{ Imprimante = @('HP LaserJet ATI-1') } -Detaliat
        $e.Campuri.Imprimanta | Should -BeExactly 'HP LaserJet ATI-1'
        ($e.Summary + ' ' + $e.Raw + ' ' + (($e.Campuri.Values | ForEach-Object { [string]$_ }) -join ' ')) | Should -Not -Match 'Ionescu'
    }
    It 'Security 4625 cu 0xC0000234: cont blocat; motivul in romana' {
        $p = @('S-1-5-18', 'ATI-07$', 'SPITAL', '0x3e7', 'S-1-0-0', 'ana.pop', 'SPITAL', '0xC0000234', '%%2307', '0x0', 2, 'User32', 'Negotiate', 'ATI-07', '-', '-', 0, '0x4f8', 'C:\Windows\System32\svchost.exe', '127.0.0.1', '0')
        $e = ConvertFrom-TestEv -Log 'Security' -P 'Microsoft-Windows-Security-Auditing' -Id 4625 -L 0 -Props $p
        $e.Category | Should -BeExactly 'Cont'
        $e.Campuri.Utilizator | Should -BeExactly 'SPITAL\ana.pop'
        $e.Campuri.Blocat | Should -BeTrue
        $e.Summary | Should -Match 'blocat'
    }
    It 'Kernel-General 1: saltul de ora in minute, cu semn' {
        $e = ConvertFrom-TestEv -P 'Microsoft-Windows-Kernel-General' -Id 1 -Props @('2026-12-17T09:03:05.0000000Z', '2026-12-17T09:15:05.0000000Z', 3)
        $e.Campuri.SaltMinute | Should -Be 12
        $e.Summary | Should -Match '-12\.0 min'
        $e.Severity | Should -BeExactly 'Warn'
    }
    It 'MsiInstaller 11707 si WindowsUpdateClient 19: ce s-a instalat (produs / KB)' {
        (ConvertFrom-TestEv -Log 'Application' -P 'MsiInstaller' -Id 11707 -Props @('Product: Adobe Acrobat Reader -- Installation completed successfully.')).Campuri.Ce | Should -BeExactly 'Adobe Acrobat Reader'
        (ConvertFrom-TestEv -P 'Microsoft-Windows-WindowsUpdateClient' -Id 19 -Props @('2026-12 Cumulative Update (KB5050000)', '{x}', 1)).Campuri.Ce | Should -BeExactly 'KB5050000'
    }
    It 'Kernel-PnP 400: dispozitiv USB recunoscut, ID scurtat (fara numar de serie)' {
        $e = ConvertFrom-TestEv -Log 'Microsoft-Windows-Kernel-PnP/Configuration' -P 'Microsoft-Windows-Kernel-PnP' -Id 400 -Props @('USB\VID_0781&PID_5567\4C530001230722117390', 'usbstor.inf')
        $e.Campuri.Usb | Should -BeTrue
        $e.Campuri.Dispozitiv | Should -BeExactly 'USB\VID_0781&PID_5567'
    }
    It 'disk 7 / miniport 129 / Ntfs 55: categoria Disc cu discul sau volumul' {
        (ConvertFrom-TestEv -P 'disk' -Id 7 -L 2 -Props @('\Device\Harddisk1\DR1')).Campuri.Disc | Should -BeExactly 'Harddisk1'
        (ConvertFrom-TestEv -P 'stornvme' -Id 129 -L 3 -Props @('\Device\RaidPort0')).Category | Should -BeExactly 'Disc'
        (ConvertFrom-TestEv -P 'Microsoft-Windows-Ntfs' -Id 55 -L 2 -Props @('D:', 'x')).Campuri.Volum | Should -BeExactly 'D:'
    }
    It 'Raw doar cu -Detaliat, redactat' {
        (ConvertFrom-TestEv -P 'Tcpip' -Id 4199 -L 2 -Props @('', '10.20.30.41', '00-1A-2B-3C-4D-5E')).Raw | Should -BeNullOrEmpty
        $e = ConvertFrom-TestEv -P 'Tcpip' -Id 4199 -L 2 -Props @('', '10.20.30.41', '00-1A-2B-3C-4D-5E') -Msg 'conflict; vezi C:\Users\ana\Desktop\Pacient Pop.pdf' -Detaliat
        $e.Raw | Should -Match '<fisier \.pdf>'
        $e.Campuri.Mac | Should -BeExactly '00-1A-2B-3C-4D-5E'
    }
    It 'UserPnp 20001 (sablonul real: 0 DriverName, 3 DeviceInstanceID, 8 InstallStatus, 9 DriverDescription)' {
        $p = @('C:\Windows\System32\DriverStore\FileRepository\hpcu250u.inf_amd64_4b6d0e4c2b4b3e12\hpcu250u.inf', '61.250.1.24923', 'HP', 'SWD\PRINTENUM\{4A5B6C7D-8E9F-4A0B-9C1D-2E3F4A5B6C7D}', 'Printer', 'False', 'True', 'True', '0x0', 'HP Universal Printing PCL 6')
        $e = ConvertFrom-TestEv -P 'Microsoft-Windows-UserPnp' -Id 20001 -Props $p
        $e.Category | Should -BeExactly 'Instalari'
        $e.Campuri.Driver | Should -BeExactly 'hpcu250u.inf'
        $e.Campuri.Ce | Should -BeExactly 'HP Universal Printing PCL 6 (hpcu250u.inf)'
        $e.Campuri.Dispozitiv | Should -BeLike 'SWD\PRINTENUM*'
        $e.Severity | Should -BeExactly 'Info'
        $p[8] = '0xE0000247'
        $e = ConvertFrom-TestEv -P 'Microsoft-Windows-UserPnp' -Id 20001 -Props $p
        $e.Severity | Should -BeExactly 'Warn'
        $e.Summary | Should -Match 'esuata \(0xE0000247\)'
    }
    It 'NDIS 10400 si NetworkProfile 10001 (sabloane reale): numele placii si al retelei' {
        $e = ConvertFrom-TestEv -P 'Microsoft-Windows-NDIS' -Id 10400 -L 3 -Props @('{5d2c1a3b-0e4f-4a6b-8c7d-9e0f1a2b3c4d}', 12, 1688849860263936, 'Intel(R) Ethernet Connection (7) I219-LM', 'The network interface has been reset because the hardware has stopped responding to the driver', 1)
        $e.Campuri.Placa | Should -BeExactly 'Intel(R) Ethernet Connection (7) I219-LM'
        $e.Summary | Should -Match 'I219-LM s-a resetat'
        $e = ConvertFrom-TestEv -Log 'Microsoft-Windows-NetworkProfile/Operational' -P 'Microsoft-Windows-NetworkProfile' -Id 10001 -L 4 -Props @('spital.local', 'spital.local', '{7e8f9a0b-1c2d-4e3f-8a4b-5c6d7e8f9a0b}', 1, 0, 2)
        $e.Campuri.ReteaNume | Should -BeExactly 'spital.local'
        $e.Category | Should -BeExactly 'Retea'
    }
    It 'SCM: eroarea unui serviciu din ServiciiIgnorate (updater) devine Warn; restul raman Error' {
        $ctx = @{ ServiceMap = @{ 'Microsoft Edge Update Service (edgeupdate)' = 'edgeupdate'; 'ATLASmed Agent' = 'AtlasAgent' }; ServiciiIgnorate = @('gupdate', 'edgeupdate', 'GoogleUpdater*') }
        $e = ConvertFrom-TestEv -P 'Service Control Manager' -Id 7000 -L 2 -Props @('Microsoft Edge Update Service (edgeupdate)', '%%1053') -Context $ctx
        $e.Campuri.Serviciu | Should -BeExactly 'edgeupdate'
        $e.Severity | Should -BeExactly 'Warn'
        (ConvertFrom-TestEv -P 'Service Control Manager' -Id 7000 -L 2 -Props @('ATLASmed Agent', '%%1053') -Context $ctx).Severity | Should -BeExactly 'Error'
    }
    It '4624: conturile virtuale DWM-n / UMFD-n (SID S-1-5-90 / S-1-5-96) sunt ignorate, utilizatorii reali nu' {
        $p = @('S-1-5-18', 'ATI-07$', 'SPITAL', '0x3e7', 'S-1-5-90-0-2', 'DWM-2', 'Window Manager', '0x1', 2)
        @(ConvertFrom-TestEv -Log 'Security' -P 'Microsoft-Windows-Security-Auditing' -Id 4624 -Props $p).Count | Should -Be 0
        $p[4] = 'S-1-5-96-0-2'; $p[5] = 'UMFD-2'; $p[6] = 'Font Driver Host'
        @(ConvertFrom-TestEv -Log 'Security' -P 'Microsoft-Windows-Security-Auditing' -Id 4624 -Props $p).Count | Should -Be 0
        $p[4] = 'S-1-5-21-1-2-3-1104'; $p[5] = 'ana.pop'; $p[6] = 'SPITAL'
        (ConvertFrom-TestEv -Log 'Security' -P 'Microsoft-Windows-Security-Auditing' -Id 4624 -Props $p).Campuri.Utilizator | Should -BeExactly 'SPITAL\ana.pop'
    }
}
