# ITAjutor Diagnostic - REGULI (date, nu cod). Interpretate de lib\Ita.Rules.ps1.
# Adaugarea unei reguli: vezi README, sectiunea "Regula noua in 5 minute". Fisier doar ASCII.
#
# Campuri disponibile in filtre (Campuri = @{ ... }) si in sabloane ({Camp}):
#   Restart: BugcheckCode, BugcheckCod, ButonPornire, Proces, Utilizator     Aplicatii: App, Modul, Cod, ModulImprimanta, Exceptie, Tip
#   Servicii: Serviciu, ServiciuAfisat     Imprimare: Imprimanta, Modul     Retea: Ip, Mac, Ssid, Placa, ReteaNume     Disc: Disc, Volum
#   Instalari: Ce, Kb, Produs, Driver, Dispozitiv     Dispozitive: Dispozitiv, Driver, Usb     Ora: SaltMinute
#   Cont: Utilizator, TipLogon, Stare, SubStare, Blocat, Ip, Statie, Sursa
#   Sabloane: si {Grup} (valoarea dupa care s-a grupat), {Numar}, {Ora} (prima dovada) si orice fapt ACUM.
# Fapte ACUM: UptimeOre, UptimeZile, RestartInAsteptare, CpuProcent, RamLiberProcent, ProcesTop, TopProcese, Utilizator,
#   DiscSistem, DiscSistemLiberProcent, DiscSistemLiberGB, Discuri, DiscFizicProbleme, Ip, IpApipa, Gateway, Dns,
#   FaraGateway, GatewayRaspunde, GatewayCazut (nu raspunde si DNS-ul nu confirma reteaua), DnsRaspunde, UnitatiRetea, UnitatiDeconectate, Spooler, SpoolerRuleaza, ImprimanteOffline,
#   CoziBlocate, CoziBlocateText, ServiciiAutoOprite, SursaOra, DecalajOraSec, DecalajOraAbsSec
@{
    Versiune = '1.0.0'

    NimicGasit = @{
        Regula  = 'NIMIC-ANORMAL'
        Scor    = 0
        Verdict = 'Nimic anormal in jurnale: nicio oprire, cadere sau eroare importanta in fereastra analizata'
        Actiune = 'Verifica fizic: cablul de alimentare si de retea (led la placa), monitorul si cablul video, tastatura/mouse, imprimanta (hartie, toner, blocaj). Intreaba utilizatorul ce anume nu merge si la ce ora, apoi ruleaza din nou cu -Ore mai mare.'
    }

    # Folosit in locul lui NimicGasit cand niciun tipar nu se potriveste DAR unii colectori nu au putut citi date:
    # nu afirmam "nimic anormal" pe date lipsa. {Colectori} = lista colectorilor indisponibili/opriti.
    DateIncomplete = @{
        Regula  = 'DATE-INCOMPLETE'
        Scor    = 10
        Verdict = 'Nicio cauza gasita in datele citite, dar verdictul e INCOMPLET: nu s-au putut citi {Colectori}'
        Actiune = 'Ruleaza din nou ca SYSTEM (MeshCentral > Run commands) sau ca administrator; daca persista, verifica serviciile Windows Event Log si WMI (Winmgmt). Pana atunci: verificarile fizice (alimentare, cablu de retea, monitor, imprimanta).'
    }

    FaraTipar = @{
        Regula  = 'FARA-TIPAR'
        Scor    = 20
        Verdict = 'Erori in jurnale ({Numar}) fara un tipar cunoscut'
        Actiune = 'Citeste CRONOLOGIA (erorile sunt mai jos), ruleaza cu -Detaliat -Format Json si trimite raportul la IT.'
    }

    # Servicii Automatic care se opresc normal (pornire la cerere/intarziata). Acceptat: wildcard *.
    ServiciiIgnorate = @('gupdate', 'gupdatem', 'GoogleUpdater*', 'edgeupdate', 'edgeupdatem', 'MapsBroker', 'RemoteRegistry',
        'sppsvc', 'wuauserv', 'BITS', 'TrustedInstaller', 'tiledatamodelsvc', 'CDPSvc', 'DoSvc', 'UsoSvc', 'WbioSrvc',
        'ShellHWDetection', 'clr_optimization_*', 'MozillaMaintenance', 'sedsvc', 'WaaSMedicSvc', 'StateRepository',
        'WMPNetworkSvc', 'SysMain', 'OneSyncSvc*', 'CDPUserSvc*', 'TabletInputService', 'AGMService', 'AdobeARMservice')

    Praguri = @{
        CoadaBlocataMinute = 10
    }

    Reguli = @(
        @{
            Id       = 'DISC-DEFECT'
            Scor     = 95
            Conditii = @(
                @{ Oricare = @(
                        @{ Evenimente = @{ Categorie = 'Disc'; Id = 7, 51 } }
                        @{ Evenimente = @{ Categorie = 'Disc'; Id = 129, 153 }; Minim = 3 }
                        @{ Acum = 'DiscFizicProbleme'; Peste = 0; Text = 'SMART raporteaza: {DiscFizicProbleme}' }
                    )
                }
            )
            Verdict  = 'Disc pe moarte: sectoare defecte, erori de citire sau resetari repetate ale controlerului'
            Actiune  = 'URGENT: backup ACUM (Desktop, Documente, PST, fisiere locale ale aplicatiilor medicale), apoi inlocuire disc. Nu rula chkdsk /r sau defragmentare inainte de backup.'
            Cheie    = '{Disc}'
            FlotaIndiciu = 'discuri defecte pe mai multe PC-uri din acelasi lot: verifica modelul/lotul si garantia'
        }
        @{
            Id       = 'USB-SUSPECT'
            Scor     = 92
            Conditii = @(
                @{ Evenimente = @{ Provider = 'Microsoft-Windows-Kernel-Power'; Id = 41 }; Cu = @{ Categorie = 'Dispozitive'; Id = 400; Campuri = @{ Usb = $true } }; InainteMinute = 5 }
            )
            Verdict  = 'Dispozitiv USB conectat cu mai putin de 5 minute inainte de cadere: {Dispozitiv}'
            Actiune  = 'Scoate dispozitivul USB {Dispozitiv} si urmareste daca PC-ul mai cade; reinstaleaza/actualizeaza driverul lui ({Driver}). Nu folosi stick-uri sau aparate necunoscute pe PC-urile clinice.'
            Script   = ''
            Cheie    = '{Dispozitiv}'
        }
        @{
            Id       = 'PIERDERE-CURENT'
            Scor     = 90
            Conditii = @(
                @{ Evenimente = @{ Provider = 'Microsoft-Windows-Kernel-Power'; Id = 41; Campuri = @{ BugcheckCode = 0 } }; Cu = @{ Provider = 'User32'; Id = 1074 }; InainteMinute = 2; Lipsa = $true }
            )
            Verdict  = 'Pierdere de curent sau blocare dura: PC-ul s-a oprit fara shutdown (opriri: {Numar})'
            Actiune  = 'Verifica UPS-ul (baterie, led de eroare), priza si prelungitorul; intreaba daca s-a luat curentul sau daca PC-ul a fost oprit din buton. Daca se repeta fara pana de curent: sursa PC-ului sau supraincalzire (praf, ventilator).'
            Cheie    = ''
            FlotaIndiciu = 'mai multe PC-uri oprite brusc in acelasi interval: cadere de curent pe circuit sau UPS comun -> serviciul tehnic/electrician'
        }
        @{
            Id       = 'REGRESIE-UPDATE'
            Scor     = 88
            Conditii = @(
                @{ Evenimente = @{ Categorie = 'Instalari'; Id = 19, 11707, 20001, 7045 }; Cu = @{ Severitate = 'Error', 'Critical'; Categorie = @{ Nu = 'Instalari', 'Cont' } }; DupaMinute = 60; DoarNoi = $true }
            )
            Verdict  = 'Regresie dupa instalare: {Ce} (instalat la {Ora}) a fost urmat de erori noi'
            Actiune  = 'Suspect principal: {Ce}. Verifica daca si alte PC-uri au aceeasi problema (Analyze-Fleet); dezinstaleaza update-ul/programul sau fa rollback la driver si anunta IT inainte de a-l distribui mai departe.'
            Cheie    = '{Ce}'
            FlotaIndiciu = 'aceeasi instalare urmata de erori pe mai multe PC-uri: opreste distributia (WSUS/Intune/GPO) si anunta IT'
        }
        @{
            Id       = 'CONFLICT-IP'
            Scor     = 85
            Conditii = @(
                @{ Evenimente = @{ Provider = 'Tcpip'; Id = 4199 } }
            )
            Verdict  = 'Conflict de adresa IP: {Ip} este folosita si de dispozitivul cu MAC {Mac}'
            Actiune  = 'Anunta IT retea: adresa {Ip} este dubla (MAC {Mac}; cauta-l in tabela switch-ului/DHCP). Temporar, daca PC-ul e pe DHCP: Fix-Retea (release/renew).'
            Script   = 'Fix-Retea'
            Cheie    = '{Ip}'
        }
        @{
            Id       = 'ECRAN-ALBASTRU'
            Scor     = 85
            Conditii = @(
                @{ Oricare = @(
                        @{ Evenimente = @{ Categorie = 'Restart'; Id = 1001 } }
                        @{ Evenimente = @{ Provider = 'Microsoft-Windows-Kernel-Power'; Id = 41; Campuri = @{ BugcheckCode = @{ Peste = 0 } } } }
                    )
                }
            )
            Verdict  = 'Ecran albastru (BSOD) cod {BugcheckCod}: cadere de driver sau hardware'
            Actiune  = 'Noteaza codul {BugcheckCod}; vezi in CRONOLOGIE ce driver/update s-a instalat inainte. Daca se repeta: test de memorie (mdsched), actualizare drivere video/retea/stocare; trimite C:\Windows\Minidump la IT.'
            Cheie    = '{BugcheckCod}'
        }
        @{
            Id       = 'DRIVER-IMPRIMANTA'
            Scor     = 82
            Conditii = @(
                @{ Evenimente = @{ Categorie = 'Servicii'; Id = 7031, 7034; Campuri = @{ Serviciu = 'Spooler', 'Print Spooler', 'Derulator*imprimare*' } } }
                @{ Evenimente = @{ Categorie = 'Imprimare'; Severitate = 'Error', 'Critical' } }
            )
            Verdict  = 'Driver de imprimanta defect: spooler-ul cade si serviciul de imprimare raporteaza erori (modul {Modul})'
            Actiune  = 'Ruleaza Fix-Imprimanta (reporneste spooler-ul, curata driverul {Modul}); daca revine, reinstaleaza driverul imprimantei {Imprimanta} de la producator (versiune noua sau driver universal).'
            Script   = 'Fix-Imprimanta'
            Cheie    = '{Imprimanta}'
            FlotaIndiciu = 'aceeasi imprimanta/driver pe mai multe PC-uri: problema e la driverul sau serverul de print, nu la PC-uri'
        }
        @{
            Id       = 'CRASH-DRIVER-IMPRIMANTA'
            Scor     = 78
            Conditii = @(
                @{ Evenimente = @{ Categorie = 'Aplicatii'; Id = 1000; Campuri = @{ ModulImprimanta = $true } }; GrupPe = 'Modul' }
            )
            Verdict  = 'Aplicatiile cad in driverul de imprimanta {Grup} (caderi: {Numar}, ex. {App}): problema e driverul, nu aplicatia'
            Actiune  = 'Ruleaza Fix-Imprimanta si reinstaleaza driverul care contine {Grup} (versiune noua de la producator sau driver universal); pana atunci tipareste pe alta imprimanta.'
            Script   = 'Fix-Imprimanta'
            Cheie    = '{Grup}'
            FlotaIndiciu = 'acelasi driver de imprimanta face aplicatiile sa cada pe mai multe PC-uri: distribuie alt driver'
        }
        @{
            Id       = 'CONT-BLOCAT'
            Scor     = 80
            Conditii = @(
                @{ Evenimente = @{ Categorie = 'Cont'; Id = 4625 }; Minim = 5; InMinute = 30 }
                @{ Evenimente = @{ Categorie = 'Cont'; Campuri = @{ Blocat = $true } } }
            )
            Verdict  = 'Cont blocat dupa o rafala de parole gresite: {Utilizator}'
            Actiune  = 'Deblocheaza contul in AD si gaseste sursa parolei vechi: tip logon {TipLogon} de la {Ip} (3 = dispozitiv/scanner/mapare din retea, 4-5 = task/serviciu cu parola veche, 2-7 = tastata gresit). Verifica telefonul (e-mail), unitatile mapate si Credential Manager.'
            Cheie    = '{Utilizator}'
            FlotaIndiciu = 'conturi blocate pe mai multe PC-uri in acelasi timp: posibila incercare de ghicire a parolelor -> IT securitate'
        }
        @{
            Id       = 'ORA-SARITA'
            Scor     = 75
            Conditii = @(
                @{ Oricare = @(
                        @{ Evenimente = @{ Categorie = 'Ora'; Id = 1; Campuri = @{ SaltMinute = @{ Peste = 2 } } } }
                        @{ Acum = 'DecalajOraAbsSec'; Peste = 120; Text = 'ora PC-ului difera cu {DecalajOraSec} s fata de {SursaOra}' }
                    )
                }
            )
            Verdict  = 'Ora sistemului a sarit cu {SaltMinute} minute: risc de erori Kerberos/autentificare (ATLASmed, mapari, e-mail)'
            Actiune  = 'Corecteaza ora (w32tm /resync /force) si verifica sursa de timp; daca saltul apare dupa fiecare pornire, schimba bateria CMOS. Dupa corectare: logoff/logon.'
            Cheie    = ''
            FlotaIndiciu = 'ora sarita pe mai multe PC-uri: problema la sursa de timp (DC/NTP)'
        }
        @{
            Id       = 'RETEA-ACUM'
            Scor     = 75
            Conditii = @(
                @{ Oricare = @(
                        @{ Acum = 'GatewayCazut'; Egal = $true; Text = 'gateway-ul {Gateway} nu raspunde la ping si nici DNS-ul nu confirma reteaua' }
                        @{ Acum = 'DnsRaspunde'; Egal = $false; Text = 'serverul DNS {Dns} nu raspunde' }
                        @{ Acum = 'IpApipa'; Egal = $true; Text = 'adresa {Ip} este APIPA (nu s-a primit IP de la DHCP)' }
                        @{ Acum = 'FaraGateway'; Egal = $true; Text = 'PC-ul nu are gateway: cablu de retea scos, Wi-Fi oprit sau DHCP cazut' }
                    )
                }
            )
            Verdict  = 'Retea nefunctionala acum (gateway, DNS sau adresa IP)'
            Actiune  = 'Ruleaza Fix-Retea; verifica cablul si priza de retea (ledul placii) sau Wi-Fi-ul. Daca mai multe PC-uri din sectie au aceeasi problema: IT retea (switch/AP).'
            Script   = 'Fix-Retea'
            Cheie    = '{Gateway}'
            FlotaIndiciu = 'retea cazuta pe mai multe PC-uri din aceeasi zona: switch/AP/cablare comuna -> IT retea'
        }
        @{
            Id       = 'EXPLORER'
            Scor     = 72
            Conditii = @(
                @{ Evenimente = @{ Categorie = 'Aplicatii'; Id = 1000, 1002; Campuri = @{ App = 'explorer.exe' } }; Minim = 2 }
            )
            Verdict  = 'Explorer (bara de start, desktop, ferestrele de foldere) cade repetat ({Numar} ori)'
            Actiune  = 'Ruleaza Fix-Explorer; daca revine, cauta extensia de shell instalata recent (modul {Modul}) si dezinstaleaz-o.'
            Script   = 'Fix-Explorer'
            Cheie    = '{Modul}'
        }
        @{
            Id       = 'SPOOLER-OPRIT'
            Scor     = 70
            Conditii = @(
                @{ Acum = 'SpoolerRuleaza'; Egal = $false; Text = 'serviciul Spooler este {Spooler}' }
            )
            Verdict  = 'Serviciul de imprimare (Spooler) este oprit acum: nu se poate tipari'
            Actiune  = 'Ruleaza Fix-Imprimanta (porneste spooler-ul si curata coada); daca se opreste din nou, vezi erorile de driver din CRONOLOGIE.'
            Script   = 'Fix-Imprimanta'
            Cheie    = ''
        }
        @{
            Id       = 'APLICATIE-INSTABILA'
            Scor     = 70
            Conditii = @(
                @{ Evenimente = @{ Categorie = 'Aplicatii'; Id = 1000, 1002; Campuri = @{ App = @{ Nu = 'explorer.exe' }; ModulImprimanta = @{ Nu = $true } } }; GrupPe = 'App'; Minim = 3 }
            )
            Verdict  = 'Aplicatia {Grup} cade sau se blocheaza repetat ({Numar} ori): problema aplicatiei, nu a PC-ului'
            Actiune  = 'Contacteaza furnizorul aplicatiei {Grup} (modul {Modul}, cod {Cod}); verifica daca exista o versiune noua. Reinstalarea Windows nu rezolva.'
            Cheie    = '{Grup}'
            FlotaIndiciu = 'aceeasi aplicatie cade pe mai multe PC-uri: problema de versiune a aplicatiei -> furnizorul'
        }
        @{
            Id       = 'DISC-PLIN'
            Scor     = 65
            Conditii = @(
                @{ Oricare = @(
                        @{ Acum = 'DiscSistemLiberProcent'; Sub = 10; Text = 'discul {DiscSistem} are doar {DiscSistemLiberProcent}% liber ({DiscSistemLiberGB} GB)' }
                        @{ Acum = 'DiscSistemLiberGB'; Sub = 5; Text = 'discul {DiscSistem} are doar {DiscSistemLiberGB} GB liberi' }
                    )
                }
            )
            Verdict  = 'Disc de sistem aproape plin: {DiscSistemLiberProcent}% liber ({DiscSistemLiberGB} GB)'
            Actiune  = 'Ruleaza Fix-Curatare (temp, cache, cos, loguri vechi); daca nu ajunge, verifica ce aplicatie umple discul (profiluri, PST, cache medical).'
            Script   = 'Fix-Curatare'
            Cheie    = ''
            FlotaIndiciu = 'disc plin pe mai multe PC-uri: un program sau o actualizare umple discul pe toate'
        }
        @{
            Id       = 'COADA-BLOCATA'
            Scor     = 60
            Conditii = @(
                @{ Acum = 'CoziBlocate'; Peste = 0; Text = 'joburi blocate: {CoziBlocateText}' }
            )
            Verdict  = 'Coada de imprimare blocata: {CoziBlocate}'
            Actiune  = 'Ruleaza Fix-CoadaPrintare (sterge joburile blocate si reporneste spooler-ul); verifica imprimanta (hartie, blocaj, eroare pe ecran).'
            Script   = 'Fix-CoadaPrintare'
            Cheie    = '{CoziBlocate}'
            FlotaIndiciu = 'aceeasi coada blocata pe mai multe PC-uri: imprimanta sau serverul de print are problema'
        }
        @{
            Id       = 'RETEA-INSTABILA'
            Scor     = 55
            Conditii = @(
                @{ Evenimente = @{ Categorie = 'Retea'; Provider = @{ Nu = 'Tcpip' } }; Minim = 5; InMinute = 60 }
            )
            Verdict  = 'Conexiune de retea instabila: {Numar} deconectari sau erori de retea'
            Actiune  = 'Ruleaza Fix-Retea; verifica semnalul Wi-Fi sau cablul/portul de switch. Daca si alte PC-uri din zona au deconectari: IT retea (AP/switch).'
            Script   = 'Fix-Retea'
            Cheie    = ''
            FlotaIndiciu = 'deconectari pe mai multe PC-uri din aceeasi zona: AP/switch -> IT retea'
        }
        @{
            Id       = 'RESURSE'
            Scor     = 55
            Conditii = @(
                @{ Oricare = @(
                        @{ Acum = 'CpuProcent'; Peste = 90; Text = 'procesor incarcat {CpuProcent}%' }
                        @{ Acum = 'RamLiberProcent'; Sub = 10; Text = 'memorie libera doar {RamLiberProcent}%' }
                    )
                }
            )
            Verdict  = 'PC suprasolicitat acum (CPU {CpuProcent}%, RAM liber {RamLiberProcent}%): cel mai mare consumator {ProcesTop}'
            Actiune  = 'Inchide sau reporneste {ProcesTop}; daca e permanent, verifica programele de la pornire si daca PC-ul are suficienta memorie (minim 8 GB).'
            Cheie    = ''
        }
        @{
            Id       = 'IMPRIMANTA-OFFLINE'
            Scor     = 50
            Conditii = @(
                @{ Acum = 'ImprimanteOffline'; Peste = 0; Text = 'imprimante offline: {ImprimanteOffline}' }
            )
            Verdict  = 'Imprimanta offline: {ImprimanteOffline}'
            Actiune  = 'Verifica imprimanta: alimentare, cablu de retea/USB, eroare pe ecran; daca e de retea, verifica ca raspunde la ping. Debifeaza "Use printer offline".'
            Cheie    = '{ImprimanteOffline}'
            FlotaIndiciu = 'aceeasi imprimanta offline pentru mai multe PC-uri: problema e la imprimanta'
        }
        @{
            Id       = 'UNITATI-RETEA'
            Scor     = 50
            Conditii = @(
                @{ Acum = 'UnitatiDeconectate'; Peste = 0; Text = 'unitati de retea fara server: {UnitatiDeconectate}' }
            )
            Verdict  = 'Unitati de retea deconectate: {UnitatiDeconectate}'
            Actiune  = 'Ruleaza Fix-UnitatiRetea; daca serverul nu raspunde nici de pe alt PC, problema e la server/retea -> IT.'
            Script   = 'Fix-UnitatiRetea'
            Cheie    = '{UnitatiDeconectate}'
            FlotaIndiciu = 'acelasi server de fisiere nu raspunde pentru mai multe PC-uri: problema la server sau retea'
        }
        @{
            Id       = 'SERVICIU-CAZUT'
            Scor     = 50
            Conditii = @(
                @{ Evenimente = @{ Categorie = 'Servicii'; Id = 7031, 7034, 7023; Campuri = @{ Serviciu = @{ Nu = 'Spooler', 'Print Spooler', 'Derulator*imprimare*' } } }; GrupPe = 'Serviciu'; Minim = 2 }
            )
            Verdict  = 'Serviciul {Grup} cade repetat ({Numar} ori)'
            Actiune  = 'Reporneste serviciul {Grup} si verifica aplicatia care il foloseste; daca e serviciul unei aplicatii medicale, anunta furnizorul.'
            Cheie    = '{Grup}'
        }
        @{
            Id       = 'GPO-ERORI'
            Scor     = 40
            Conditii = @(
                @{ Evenimente = @{ Categorie = 'GPO'; Severitate = 'Error', 'Critical' }; Minim = 3 }
            )
            Verdict  = 'Politicile de grup (GPO) nu se aplica: {Numar} erori'
            Actiune  = 'Verifica legatura cu controlerul de domeniu (retea, DNS, ora), apoi gpupdate /force. Daca persista: IT (AD/DNS).'
            Cheie    = ''
            FlotaIndiciu = 'GPO esuat pe mai multe PC-uri: problema la controlerul de domeniu sau DNS'
        }
        @{
            Id       = 'RESTART-IN-ASTEPTARE'
            Scor     = 30
            Conditii = @(
                @{ Oricare = @(
                        @{ Acum = 'RestartInAsteptare'; Egal = $true; Text = 'Windows asteapta un restart dupa update-uri' }
                        @{ Acum = 'UptimeZile'; Peste = 14; Text = 'PC pornit de {UptimeZile} zile' }
                    )
                }
            )
            Verdict  = 'Restart necesar: update-uri in asteptare sau PC pornit de {UptimeZile} zile'
            Actiune  = 'Planifica un restart cand utilizatorul permite (nu in timpul unei proceduri); multe probleme minore dispar dupa restart.'
            Cheie    = ''
        }
    )
}
