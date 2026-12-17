# ITAjutor Diagnostic

Raspunde in cel mult 30 de secunde, pe un PC lent de spital, la intrebarea:
**"Ce s-a intamplat pe acest calculator in ultimele N ore, care e cauza si ce fac acum?"**

- Ruleaza ca SYSTEM din MeshCentral (Run commands > PowerShell), in Windows PowerShell 5.1, pe Windows 10/11 in domeniu.
- Iesire text ASCII, maxim 60 de linii: **VERDICT** (top 3 cauze, cu dovezi si actiune concreta), **FOTOGRAFIE ACUM**, **CRONOLOGIE**.
- Alte formate: `-Format Json` (complet) si `-Format OneLine` (o linie per PC, pentru analiza de flota).
- `Analyze-Fleet.ps1` primeste iesirea de la zeci de PC-uri (lipita din MeshCentral) si gaseste tipare comune.

Cuprins: [Ce face si ce nu face](#ce-face-si-ce-nu-face) | [Structura](#structura) | [Instalare](#instalare) |
[Rulare din MeshCentral](#rulare-din-meshcentral) | [Exemple de iesire](#exemple-de-iesire-generate-din-fixture-uri) |
[Ce detecteaza / ce NU detecteaza](#ce-detecteaza-si-ce-nu-detecteaza) | [Surse de evenimente](#surse-de-evenimente-si-marcajul-neverificat) |
[Regula noua in 5 minute](#regula-noua-in-5-minute) | [Confidentialitate](#confidentialitate) | [Performanta](#performanta) |
[Semnare si GravityZone](#semnare-authenticode-si-exceptia-gravityzone) | [Teste](#teste) | [Limitari](#limitari-cunoscute) | [Presupuneri](#presupuneri)

## Ce face si ce nu face

| | |
|---|---|
| Citeste | Jurnalele Windows cu `Get-WinEvent -FilterHashtable` (filtrare pe server, `MaxEvents`), WMI/CIM (disc, imprimante, cozi, servicii, retea, CPU/RAM), registrul (restart in asteptare, unitati de retea ale utilizatorilor logati), `w32tm` (sursa si decalajul orei). |
| Scrie | Doar raportul, in `C:\ProgramData\ITAjutor\diagnostic\` (ultimele 20; dosar accesibil doar SYSTEM si Administrators). |
| NU modifica | Nimic pe PC: nu porneste/opreste servicii, nu sterge cozi, nu schimba setari. Actiunile (`Fix-Imprimanta`, `Fix-CoadaPrintare`, `Fix-Retea`, `Fix-Explorer`, `Fix-Curatare`, `Fix-UnitatiRetea`) sunt doar RECOMANDATE; sunt scripturile ITAjutor existente, nu fac parte din acest folder. |
| Retea | Doar local: ping catre gateway si catre serverele unitatilor de retea mapate, o interogare DNS (numele domeniului) catre serverul DNS configurat, `w32tm /stripchart` (1 esantion) catre sursa de timp configurata. Nicio descarcare, niciun upload, nicio telemetrie. |
| NU colecteaza | Continut de fisiere, nume de documente (inclusiv numele joburilor de tiparire), istoric browser, capturi de ecran, parole, continutul mesajelor, titluri de ferestre. Vezi [Confidentialitate](#confidentialitate). |

## Structura

```text
itajutor-diagnostic\
  Invoke-ItaDiagnostic.ps1     punctul de intrare (ruleaza pe PC-ul analizat)
  Analyze-Fleet.ps1            analiza de flota (ruleaza pe PC-ul tehnicianului)
  rules\ItaReguli.psd1         REGULILE: date, nu cod (scor, conditii, verdict, actiune)
  lib\Ita.Model.ps1            modelul comun, deduplicarea, Protect-ItaText (redactarea datelor personale)
  lib\Ita.Normalize.ps1        eveniment Windows -> model comun (campuri din Properties, independent de limba)
  lib\Ita.Collectors.ps1       tabelul surselor (Get-ItaSursa) si cei 12 colectori, cate o functie per categorie
  lib\Ita.Engine.ps1           rulare paralela cu buget de timp, raportul, salvarea (ultimele 20)
  lib\Ita.Rules.ps1            interpretorul de reguli
  lib\Ita.Render.ps1           Text (max 60 linii) / Json / OneLine
  lib\Ita.Fleet.ps1            tiparele de flota
  tests\                       teste Pester 5 si fixture-uri realiste (tests\fixtures)
  tools\Test-All.ps1           toate verificarile (Pester + calitate + README la zi)
  tools\Update-ReadmeExamples.ps1   regenereaza exemplele din acest README din fixture-uri
  tools\Test-ItaProviders.ps1  pe un PC Windows real: verifica providerii si ID-urile din Get-ItaSursa
  tools\ItaFixture.ps1         doar pentru teste: evenimente simulate din fixture-uri
  PSScriptAnalyzerSettings.psd1
```

Model comun al unui eveniment: `Time, Category, Severity (Info/Warn/Error/Critical), Provider, Id, Summary` (romana fara
diacritice, redactat), `Count, First, Last` dupa deduplicare si `Raw` (mesajul brut redactat) doar cu `-Detaliat`.
Deduplicare: acelasi Provider + Id + mesaj normalizat (cifrele ignorate) -> o singura linie `x200 (09:12-11:40)`.

## Instalare

1. Copiaza pe fiecare PC folderul in `C:\Program Files\ITAjutor\Diagnostic\` (fisierele `Invoke-ItaDiagnostic.ps1`,
   `lib\`, `rules\`; `tests\` si `tools\` nu sunt necesare pe PC-uri). In `Program Files` doar administratorii pot
   modifica scripturile, iar ele ruleaza ca SYSTEM: nu le pune intr-un dosar in care pot scrie utilizatorii.
2. Semneaza fisierele inainte de distribuire (vezi [Semnare](#semnare-authenticode-si-exceptia-gravityzone)).
3. Rapoartele apar in `C:\ProgramData\ITAjutor\diagnostic\diag-<PC>-<yyyyMMdd-HHmmss>.json` si `.txt`; dosarul e creat la
   prima rulare cu drepturi doar pentru SYSTEM si Administrators; se pastreaza ultimele 20 de rapoarte.

## Rulare din MeshCentral

### Un PC

MeshCentral > dispozitivul > **Run commands**: tip **PowerShell**, rulat ca **agent (SYSTEM)**, nu ca utilizatorul logat
(numele exacte ale optiunilor difera intre versiunile MeshCentral). Comanda:

```powershell
& 'C:\Program Files\ITAjutor\Diagnostic\Invoke-ItaDiagnostic.ps1' -Ore 24
```

| Varianta | Cand |
|---|---|
| `-Ore 72` | luni dimineata ("de vineri nu merge") |
| `-Detaliat` | adauga timpii fiecarui colector (TIMPI) si mesajele brute redactate in raportul salvat |
| `-Format Json` | raportul complet in consola (de trimis la IT) |
| `-Format OneLine` | o singura linie: `ITAJUTOR \| PC \| user \| scor \| verdict \| actiune \| regula \| ora \| cheie` |
| `-BugetSecunde 60` | PC foarte lent (implicit 30 s) |
| `-FaraSalvare` | nu scrie raportul pe disc |

Codul de iesire este 0; 1 doar la o eroare neprevazuta, care e afisata tot ca text clar (in OneLine: o linie
`ITAJUTOR | PC | - | 0 | EROARE ITAjutor: ...`, recunoscuta de Analyze-Fleet).

### Un grup de PC-uri

1. MeshCentral > selecteaza PC-urile (sau grupul) > actiune de grup **Run commands**, PowerShell, ca agent (SYSTEM):

   ```powershell
   & 'C:\Program Files\ITAjutor\Diagnostic\Invoke-ItaDiagnostic.ps1' -Ore 24 -Format OneLine
   ```

2. Copiaza TOT textul rezultat intr-un fisier (ex. `flota.txt`). Antetele MeshCentral, liniile goale si orice alt text
   sunt ignorate; numele PC-ului e in fiecare linie. Se pot amesteca linii OneLine si rapoarte `-Format Json`; pentru
   fiecare PC conteaza ultimul rezultat (Json are prioritate fata de OneLine).
3. Pe PC-ul tehnicianului:

   ```powershell
   .\Analyze-Fleet.ps1 -Cale .\flota.txt
   Get-Clipboard | .\Analyze-Fleet.ps1                    # direct din clipboard
   .\Analyze-Fleet.ps1 -Cale .\flota.txt -FereastraMinute 15 -MinimPc 3
   .\Analyze-Fleet.ps1 -Cale .\flota.txt -SectieRegex '^(?<s>[A-Z]+)'   # sectia = literele de la inceputul numelui
   ```

Analyze-Fleet gaseste: aceeasi cauza (regula + cheie) pe mai multe PC-uri, cu gruparea in timp; aceeasi imprimanta sau
partajare cu probleme diferite; acelasi server (`\\server`) in chei diferite; un val de probleme diferite in acelasi
interval; sectiile afectate (din prefixul numelui PC: `ATI-07` -> `ATI`); cazurile izolate; PC-urile unde ITAjutor nu a
rulat corect. Nu foloseste reteaua.

## Exemple de iesire (generate din fixture-uri)

Blocurile de mai jos NU sunt scrise de mana: `tools\Update-ReadmeExamples.ps1` le regenereaza din
`tests\fixtures\evenimente\*.json` (evenimente realiste, cu acelasi format ca `Get-WinEvent`), iar `tools\Test-All.ps1`
esueaza daca README-ul nu mai corespunde codului. Ora de referinta a fixture-urilor: 2026-12-17 12:00.

### ATI-07: regresie dupa un update cumulativ (driver de imprimanta, spooler, aplicatie medicala)

<!-- EXEMPLU:ati-07-text -->
```text
ITAjutor Diagnostic 1.0.0 | PC ATI-07 | user SPITAL\ana.pop | 2026-12-17 12:00 | ultimele 24 h
=== VERDICT (top 3 cauze, scor 0-100) ===
1. [88] Regresie dupa instalare: KB5050000 (instalat la 08:40) a fost urmat de erori noi  (REGRESIE-UPDATE)
   dovada : 08:40 WindowsUpdateClient 19: Update instalat: 2026-12 Actualizare cumulativa pentru Windows 11 Version 24H2 pentru sisteme x64 (KB5050...
   dovada : 09:05 PrintService 808: Spooler-ul nu a putut incarca modulul de driver hpcui6.dll
   dovada : 09:05-09:18 Service Control Manager 7031 x2: Serviciul Print Spooler s-a oprit neasteptat (de 2 ori); Windows il reporneste
   dovada : (+2 alte dovezi in raportul JSON)
   ACTIUNE: Suspect principal: KB5050000. Verifica daca si alte PC-uri au aceeasi problema (Analyze-Fleet); dezinstaleaza update-ul/programul sau fa
            rollback la driver si anunta IT inainte de a-l distribui mai departe.
2. [82] Driver de imprimanta defect: spooler-ul cade si serviciul de imprimare raporteaza erori (modul hpcui6.dll)  (DRIVER-IMPRIMANTA)
   dovada : 09:05 PrintService 808: Spooler-ul nu a putut incarca modulul de driver hpcui6.dll
   dovada : 09:05-09:18 Service Control Manager 7031 x2: Serviciul Print Spooler s-a oprit neasteptat (de 2 ori); Windows il reporneste
   dovada : (+1 alte dovezi in raportul JSON)
   ACTIUNE: Ruleaza Fix-Imprimanta (reporneste spooler-ul, curata driverul hpcui6.dll); daca revine, reinstaleaza driverul imprimantei HP LaserJet
            ATI-1 de la producator (versiune noua sau driver universal).
3. [78] Aplicatiile cad in driverul de imprimanta hpcui6.dll (caderi: 3, ex. EXCEL.EXE): problema e driverul, nu aplicatia  (CRASH-DRIVER-IMPRIMANTA)
   dovada : 09:24-10:47 Application Error 1000 x3: EXCEL.EXE a cazut (modul hpcui6.dll, cod 0xC0000005) in driverul de imprimanta
   ACTIUNE: Ruleaza Fix-Imprimanta si reinstaleaza driverul care contine hpcui6.dll (versiune noua de la producator sau driver universal); pana atunci
            tipareste pe alta imprimanta.
=== FOTOGRAFIE ACUM ===
 Sistem  : pornit de 74.5 h | restart in asteptare: DA | CPU 18% | RAM liber 37%
 Disc    : C: 38% liber (45.1 GB) | probleme SMART: niciuna
 Procese : EXCEL 9% 610 MB, ATLASmed 4% 430 MB, MsMpEng 3% 220 MB, spoolsv 2% 95 MB, explorer 1% 130 MB
 Retea   : IP 10.20.30.41 | gateway 10.20.30.1 raspunde | DNS 10.20.0.10, 10.20.0.11 raspunde | unitati: Z: \\srv-fs01\date OK
 Imprim. : spooler Running | offline: niciuna | cozi blocate: HP LaserJet ATI-1 (3 joburi, 41 min)
 Servicii Automatic oprite: niciunul | Ora: decalaj 0.2 s fata de DC01.spital.local
=== CRONOLOGIE (ultimele 24 h: 9 tipuri, 16 evenimente) ===
 12-16 13:05-11:40 INFO Cont        Security-Auditing 4624 x4: Autentificare reusita SPITAL\ana.pop (deblocare)
 06:10       INFO Instalari   MsiInstaller 11707: Program instalat: Adobe Acrobat Reader
 08:40       INFO Instalari   WindowsUpdateClient 19: Update instalat: 2026-12 Actualizare cumulativa pentru Windows 11 Version 24H2 pentru sisteme...
 09:05       EROR Imprimare   PrintService 808: Spooler-ul nu a putut incarca modulul de driver hpcui6.dll
 09:05-09:18 EROR Servicii    Service Control Manager 7031 x2: Serviciul Print Spooler s-a oprit neasteptat (de 2 ori); Windows il reporneste
 09:18       EROR Imprimare   PrintService 372: Un document nu s-a putut tipari la imprimanta HP LaserJet ATI-1
 09:24-10:47 EROR Aplicatii   Application Error 1000 x3: EXCEL.EXE a cazut (modul hpcui6.dll, cod 0xC0000005) in driverul de imprimanta
 09:24       INFO Aplicatii   Windows Error Reporting 1001: Raport WER APPCRASH: EXCEL.EXE
 11:30-11:31 AVRT Disc        disk 153 x2: Operatie de disc reincercata (disc lent sau defect)
COLECTORI: 12/12 ok
```
<!-- /EXEMPLU -->

### CARD-03: oprire bruska fara shutdown, ora sarita, jurnalul Security inaccesibil (`-Detaliat`)

<!-- EXEMPLU:card-03-text -->
```text
ITAjutor Diagnostic 1.0.0 | PC CARD-03 | user SPITAL\ion.vasile | 2026-12-17 12:00 | ultimele 24 h
=== VERDICT (top 3 cauze, scor 0-100) ===
1. [90] Pierdere de curent sau blocare dura: PC-ul s-a oprit fara shutdown (opriri: 1)  (PIERDERE-CURENT)
   dovada : 11:02 Kernel-Power 41: Repornire fara oprire curata (curent cazut sau PC blocat)
   ACTIUNE: Verifica UPS-ul (baterie, led de eroare), priza si prelungitorul; intreaba daca s-a luat curentul sau daca PC-ul a fost oprit din buton.
            Daca se repeta fara pana de curent: sursa PC-ului sau supraincalzire (praf, ventilator).
2. [75] Ora sistemului a sarit cu 12 minute: risc de erori Kerberos/autentificare (ATLASmed, mapari, e-mail)  (ORA-SARITA)
   dovada : 11:15 Kernel-General 1: Ora sistemului s-a schimbat cu +12.0 min
   ACTIUNE: Corecteaza ora (w32tm /resync /force) si verifica sursa de timp; daca saltul apare dupa fiecare pornire, schimba bateria CMOS. Dupa
            corectare: logoff/logon.
3. [40] Politicile de grup (GPO) nu se aplica: 3 erori  (GPO-ERORI)
   dovada : 11:02 GroupPolicy 1129 x2: GPO: nu exista conexiune la controlerul de domeniu
   dovada : 11:03 GroupPolicy 1055: GPO: numele calculatorului nu a putut fi rezolvat (DNS/domeniu)
   ACTIUNE: Verifica legatura cu controlerul de domeniu (retea, DNS, ora), apoi gpupdate /force. Daca persista: IT (AD/DNS).
=== FOTOGRAFIE ACUM ===
 Sistem  : pornit de 0.8 h | restart in asteptare: NU | CPU 9% | RAM liber 52%
 Disc    : C: 61% liber (145.2 GB) | probleme SMART: niciuna
 Procese : ATLASmed 4% 390 MB, MsMpEng 3% 200 MB, explorer 1% 110 MB, chrome 1% 340 MB, svchost 0% 60 MB
 Retea   : IP 10.20.50.23 | gateway 10.20.50.1 raspunde | DNS 10.20.0.10, 10.20.0.11 raspunde | unitati: Z: \\srv-fs01\cardio OK
 Imprim. : spooler Running | offline: niciuna | cozi blocate: niciuna
 Servicii Automatic oprite: niciunul | Ora: decalaj -0.4 s fata de DC01.spital.local
=== CRONOLOGIE (ultimele 24 h: 7 tipuri, 8 evenimente) ===
 12-16 16:20 INFO Dispozitive Kernel-PnP 400: Dispozitiv configurat: HID\VID_046D&PID_C077 (input.inf)
 11:02       INFO Restart     EventLog 6005: Windows a pornit
 11:02       EROR Restart     EventLog 6008: Oprirea anterioara a PC-ului a fost neasteptata
 11:02       CRIT Restart     Kernel-Power 41: Repornire fara oprire curata (curent cazut sau PC blocat)
 11:02       EROR GPO         GroupPolicy 1129 x2: GPO: nu exista conexiune la controlerul de domeniu
 11:03       EROR GPO         GroupPolicy 1055: GPO: numele calculatorului nu a putut fi rezolvat (DNS/domeniu)
 11:15       AVRT Ora         Kernel-General 1: Ora sistemului s-a schimbat cu +12.0 min
COLECTORI: 11/12 ok | indisponibil: Cont | Cont: nicio sursa disponibila (Attempted to perform an unauthorized operation.)
TIMPI (ms): Cont 40, Retea 2150, Servicii 450, Ora 1830, Imprimare 920, Sistem 1240, Restart 310, Aplicatii 280, Disc 380, Instalari 260, Dispozitive
            190, GPO 230 | total 2500
```
<!-- /EXEMPLU -->

### LAB-02: PC sanatos

<!-- EXEMPLU:lab-02-text -->
```text
ITAjutor Diagnostic 1.0.0 | PC LAB-02 | user SPITAL\lab.user | 2026-12-17 12:00 | ultimele 24 h
=== VERDICT (top 3 cauze, scor 0-100) ===
1. [0] Nimic anormal in jurnale: nicio oprire, cadere sau eroare importanta in fereastra analizata  (NIMIC-ANORMAL)
   dovada : Nicio eroare sau oprire anormala in fereastra analizata
   ACTIUNE: Verifica fizic: cablul de alimentare si de retea (led la placa), monitorul si cablul video, tastatura/mouse, imprimanta (hartie, toner,
            blocaj). Intreaba utilizatorul ce anume nu merge si la ce ora, apoi ruleaza din nou cu -Ore mai mare.
=== FOTOGRAFIE ACUM ===
 Sistem  : pornit de 4.5 h | restart in asteptare: NU | CPU 7% | RAM liber 48%
 Disc    : C: 54% liber (128 GB) | probleme SMART: niciuna
 Procese : chrome 3% 610 MB, LabLink 2% 280 MB, MsMpEng 1% 190 MB, explorer 1% 100 MB, svchost 0% 55 MB
 Retea   : IP 10.20.40.12 | gateway 10.20.40.1 raspunde | DNS 10.20.0.10, 10.20.0.11 raspunde | unitati: L: \\srv-fs01\laborator OK
 Imprim. : spooler Running | offline: niciuna | cozi blocate: niciuna
 Servicii Automatic oprite: niciunul | Ora: decalaj 0.1 s fata de DC01.spital.local
=== CRONOLOGIE (ultimele 24 h: 6 tipuri, 6 evenimente) ===
 12-16 14:02 INFO Instalari   WindowsUpdateClient 19: Update instalat: Actualizare de securitate pentru Microsoft Defender Antivirus - KB2267602 (V...
 07:29       INFO Restart     User32 1074: Oprire/repornire ceruta (restart) de RuntimeBroker.exe, utilizator SPITAL\lab.user
 07:29       INFO Restart     EventLog 6006: Windows s-a oprit curat
 07:30       INFO Restart     EventLog 6005: Windows a pornit
 07:31       INFO Cont        Security-Auditing 4624: Autentificare reusita SPITAL\lab.user (la tastatura)
 10:12       INFO Cont        Security-Auditing 4624: Autentificare reusita SPITAL\lab.user (deblocare)
COLECTORI: 12/12 ok
```
<!-- /EXEMPLU -->

### OneLine (aceleasi trei PC-uri)

<!-- EXEMPLU:oneline -->
```text
ITAJUTOR | ATI-07 | SPITAL\ana.pop | 88 | Regresie dupa instalare: KB5050000 (instalat la 08:40) a fost urmat de erori noi | Suspect principal: KB5050000. Verifica daca si alte PC-uri au aceeasi problema (Analyze-Fleet); dezinstaleaza update-ul/programul sau fa rollback la driver s... | REGRESIE-UPDATE | 2026-12-17T08:40 | KB5050000
ITAJUTOR | CARD-03 | SPITAL\ion.vasile | 90 | Pierdere de curent sau blocare dura: PC-ul s-a oprit fara shutdown (opriri: 1) | Verifica UPS-ul (baterie, led de eroare), priza si prelungitorul; intreaba daca s-a luat curentul sau daca PC-ul a fost oprit din buton. Daca se repeta fara ... | PIERDERE-CURENT | 2026-12-17T11:02 | -
ITAJUTOR | LAB-02 | SPITAL\lab.user | 0 | Nimic anormal in jurnale: nicio oprire, cadere sau eroare importanta in fereastra analizata | Verifica fizic: cablul de alimentare si de retea (led la placa), monitorul si cablul video, tastatura/mouse, imprimanta (hartie, toner, blocaj). Intreaba uti... | NIMIC-ANORMAL | - | -
```
<!-- /EXEMPLU -->

### Json (fragment: o cauza, doua evenimente, doi colectori; raportul complet are toate listele)

<!-- EXEMPLU:json-fragment -->
```text
{
  "Instrument": "ITAjutor Diagnostic",
  "Versiune": "1.0.0",
  "Pc": "ATI-07",
  "Utilizator": "SPITAL\\ana.pop",
  "Generat": "2026-12-17T12:00:00",
  "Ore": 24,
  "De": "2026-12-16T12:00:00",
  "Pana": "2026-12-17T12:00:00",
  "Scor": 88,
  "Regula": "REGRESIE-UPDATE",
  "Verdict": "Regresie dupa instalare: KB5050000 (instalat la 08:40) a fost urmat de erori noi",
  "Actiune": "Suspect principal: KB5050000. Verifica daca si alte PC-uri au aceeasi problema (Analyze-Fleet); dezinstaleaza update-ul/programul sau fa rollback la driver si anunta IT inainte de a-l distribui mai departe.",
  "Cauze": [
    {
      "Regula": "REGRESIE-UPDATE",
      "Scor": 88,
      "Verdict": "Regresie dupa instalare: KB5050000 (instalat la 08:40) a fost urmat de erori noi",
      "Actiune": "Suspect principal: KB5050000. Verifica daca si alte PC-uri au aceeasi problema (Analyze-Fleet); dezinstaleaza update-ul/programul sau fa rollback la driver si anunta IT inainte de a-l distribui mai departe.",
      "Script": "",
      "Cheie": "KB5050000",
      "Ora": "2026-12-17T08:40:12",
      "Dovezi": [
        "08:40 WindowsUpdateClient 19: Update instalat: 2026-12 Actualizare cumulativa pentru Windows 11 Version 24H2 pentru sisteme x64 (KB5050000)",
        "09:05 PrintService 808: Spooler-ul nu a putut incarca modulul de driver hpcui6.dll",
        "09:05-09:18 Service Control Manager 7031 x2: Serviciul Print Spooler s-a oprit neasteptat (de 2 ori); Windows il reporneste",
        "09:18 PrintService 372: Un document nu s-a putut tipari la imprimanta HP LaserJet ATI-1",
        "09:24 Application Error 1000: EXCEL.EXE a cazut (modul hpcui6.dll, cod 0xC0000005) in driverul de imprimanta"
      ]
    }
  ],
  "Acum": {
    "CoziBlocate": [
      "HP LaserJet ATI-1"
    ],
    "CoziBlocateText": [
      "HP LaserJet ATI-1 (3 joburi, 41 min)"
    ],
    "CpuProcent": 18,
    "DecalajOraAbsSec": 0.2,
    "DecalajOraSec": 0.2,
    "DiscFizicProbleme": [],
    "DiscSistem": "C:",
    "DiscSistemLiberGB": 45.1,
    "DiscSistemLiberProcent": 38,
    "Discuri": [
      "C: 38% liber (45.1 GB)"
    ],
    "Dns": [
      "10.20.0.10",
      "10.20.0.11"
    ],
    "DnsRaspunde": true,
    "Gateway": "10.20.30.1",
    "GatewayRaspunde": true,
    "ImprimanteOffline": [],
    "Ip": "10.20.30.41",
    "IpApipa": false,
    "ProcesTop": "EXCEL (9% CPU, 610 MB)",
    "RamLiberProcent": 37,
    "RestartInAsteptare": true,
    "ServiciiAutoOprite": [],
    "Spooler": "Running",
    "SpoolerRuleaza": true,
    "SursaOra": "DC01.spital.local",
    "TopProcese": [
      "EXCEL 9% 610 MB",
      "ATLASmed 4% 430 MB",
      "MsMpEng 3% 220 MB",
      "spoolsv 2% 95 MB",
      "explorer 1% 130 MB"
    ],
    "UnitatiDeconectate": [],
    "UnitatiRetea": [
      "Z: \\\\srv-fs01\\date OK"
    ],
    "UptimeOre": 74.5,
    "UptimeZile": 3.1,
    "Utilizator": "SPITAL\\ana.pop"
  },
  "Evenimente": [
    {
      "Time": "2026-12-17T11:40:05",
      "Category": "Cont",
      "Severity": "Info",
      "Provider": "Microsoft-Windows-Security-Auditing",
      "Id": 4624,
      "Summary": "Autentificare reusita SPITAL\\ana.pop (deblocare)",
      "Count": 4,
      "First": "2026-12-16T13:05:11",
      "Last": "2026-12-17T11:40:05",
      "Campuri": {
        "Ip": "127.0.0.1",
        "Semnatura": "Microsoft-Windows-Security-Auditing|4624|",
        "TipLogon": 7,
        "Utilizator": "SPITAL\\ana.pop"
      },
      "Raw": null
    },
    {
      "Time": "2026-12-17T06:10:22",
      "Category": "Instalari",
      "Severity": "Info",
      "Provider": "MsiInstaller",
      "Id": 11707,
      "Summary": "Program instalat: Adobe Acrobat Reader",
      "Count": 1,
      "First": "2026-12-17T06:10:22",
      "Last": "2026-12-17T06:10:22",
      "Campuri": {
        "Ce": "Adobe Acrobat Reader",
        "Produs": "Adobe Acrobat Reader",
        "Semnatura": "MsiInstaller|11707|"
      },
      "Raw": null
    }
  ],
  "Colectori": [
    {
      "Nume": "Cont",
      "Stare": "ok",
      "Ms": 2140,
      "Numar": 4,
      "Eroare": "",
      "Avertismente": []
    },
    {
      "Nume": "Retea",
      "Stare": "ok",
      "Ms": 1830,
      "Numar": 0,
      "Eroare": "",
      "Avertismente": []
    }
  ],
  "DurataMs": 2490
}
```
<!-- /EXEMPLU -->

### Analyze-Fleet pe iesirea lipita din MeshCentral (`tests\fixtures\flota\lipire-meshcentral.txt`)

<!-- EXEMPLU:flota -->
```text
ITAjutor Analiza flota | 15 PC-uri (16 OneLine, 0 Json) | 12 cu cauza identificata | 2 fara cauza (nimic anormal / fara tipar) | 1 cu eroare ITAjutor
=== TIPARE (sortate dupa numarul de PC-uri) ===
1. [5 PC] REGRESIE-UPDATE KB5050000
   Detalii: grupate in timp: 5 PC in 2026-12-17 08:40-09:02 | sectii: ATI 5/5
   PC-uri : ATI-01, ATI-02, ATI-03, ATI-04, ATI-05
   Indiciu: aceeasi instalare urmata de erori pe mai multe PC-uri: opreste distributia (WSUS/Intune/GPO) si anunta IT
   Actiune: Suspect principal: KB5050000. Verifica daca si alte PC-uri au aceeasi problema (Analyze-Fleet); dezinstaleaza update-ul/programul sau fa rollback la driver s...
2. [3 PC] Acelasi server \\srv-print01
   Detalii: COADA-BLOCATA x1, DRIVER-IMPRIMANTA x1, IMPRIMANTA-OFFLINE x1 | resurse: \\srv-print01\HP-REC-1, \\srv-print01\HP-LAB-1
   PC-uri : RECEPTIE-01, RECEPTIE-02, LAB-05
   Indiciu: probleme cu mai multe resurse de pe acelasi server: verifica serverul (spooler/partajari/retea)
3. [3 PC] PIERDERE-CURENT
   Detalii: grupate in timp: 3 PC in 2026-12-17 11:02-11:04 | sectii: CARD 3/3
   PC-uri : CARD-01, CARD-02, CARD-04
   Indiciu: mai multe PC-uri oprite brusc in acelasi interval: cadere de curent pe circuit sau UPS comun -> serviciul tehnic/electrician
   Actiune: Verifica UPS-ul (baterie, led de eroare), priza si prelungitorul; intreaba daca s-a luat curentul sau daca PC-ul a fost oprit din buton. Daca se repeta fara...
4. [2 PC] Aceeasi resursa \\srv-print01\HP-REC-1
   Detalii: COADA-BLOCATA, DRIVER-IMPRIMANTA | sectii: RECEPTIE 2/3
   PC-uri : RECEPTIE-01, RECEPTIE-02
   Indiciu: mai multe PC-uri au probleme diferite cu aceeasi imprimanta/partajare: problema e la ea, nu la PC-uri
=== SECTII (dupa prefixul numelui PC) ===
 ATI          5 PC |   5 cu cauza | REGRESIE-UPDATE x5
 CARD         3 PC |   3 cu cauza | PIERDERE-CURENT x3
 LAB          4 PC |   2 cu cauza | DISC-DEFECT x1, IMPRIMANTA-OFFLINE x1
 RECEPTIE     3 PC |   2 cu cauza | COADA-BLOCATA x1, DRIVER-IMPRIMANTA x1
=== CAZURI IZOLATE (doar pe un PC) ===
 LAB-03 [95] DISC-DEFECT: Disc pe moarte: sectoare defecte, erori de citire sau resetari repetate ale controlerului
=== ITAjutor NU a rulat corect ===
 LAB-04: EROARE ITAjutor: Cannot find path 'C:\Program Files\ITAjutor\Diagnostic\lib' because it does not exist.
```
<!-- /EXEMPLU -->

## Ce detecteaza si ce NU detecteaza

Fiecare cauza are un scor 0-100; se afiseaza primele 3, cu dovezile (evenimente sau fapte ACUM) si actiunea.

| Detecteaza | Dovada | Regula (scor) | Actiune recomandata |
|---|---|---|---|
| Disc pe moarte | disk 7/51; 129/153 de cel putin 3 ori; SMART `Pred Fail` (Win32_DiskDrive) | DISC-DEFECT (95) | URGENT: backup, apoi inlocuire disc |
| Dispozitiv USB inainte de cadere | Kernel-PnP 400 (USB) cu < 5 min inainte de Kernel-Power 41 | USB-SUSPECT (92) | scoate dispozitivul, driverul lui |
| Pierdere de curent / blocare dura | Kernel-Power 41 cu BugcheckCode 0 fara User32 1074 in cele 2 min dinainte | PIERDERE-CURENT (90) | UPS, priza, sursa PC |
| Regresie dupa update/instalare/driver | WindowsUpdateClient 19, MsiInstaller 11707, UserPnp 20001, SCM 7045 urmate in 60 min de erori NOI | REGRESIE-UPDATE (88) | rollback, verificare in flota |
| Conflict de IP | Tcpip 4199 (IP + MAC) | CONFLICT-IP (85) | Fix-Retea, IT retea |
| Ecran albastru | BugCheck 1001 / Kernel-Power 41 cu cod | ECRAN-ALBASTRU (85) | cod, minidump, drivere |
| Driver de imprimanta defect | SCM 7031/7034 Spooler + erori PrintService/Admin | DRIVER-IMPRIMANTA (82) | Fix-Imprimanta |
| Aplicatii care cad in driverul de imprimanta | Application Error 1000 cu modul din `\spool\drivers\` | CRASH-DRIVER-IMPRIMANTA (78) | Fix-Imprimanta, alt driver |
| Cont blocat | rafala >= 5 x 4625 in 30 min + blocare (4740 sau 4625 cu 0xC0000234) | CONT-BLOCAT (80) | deblocare AD, sursa parolei vechi |
| Ora sarita | Kernel-General 1 cu salt > 2 min sau decalaj `w32tm` > 120 s | ORA-SARITA (75) | `w32tm /resync`, baterie CMOS |
| Retea cazuta ACUM | serverul DNS nu raspunde; gateway fara raspuns la ping cand nici DNS-ul nu confirma reteaua; adresa APIPA; fara gateway | RETEA-ACUM (75) | Fix-Retea, cablu/Wi-Fi |
| Explorer cade | 1000/1002 `explorer.exe` de cel putin 2 ori | EXPLORER (72) | Fix-Explorer |
| Spooler oprit acum | starea serviciului Spooler | SPOOLER-OPRIT (70) | Fix-Imprimanta |
| Aplicatie instabila | aceeasi aplicatie 1000/1002 de cel putin 3 ori | APLICATIE-INSTABILA (70) | furnizorul aplicatiei |
| Disc de sistem plin | < 10% sau < 5 GB liberi | DISC-PLIN (65) | Fix-Curatare |
| Coada de imprimare blocata | joburi mai vechi de 10 min sau in eroare/pauza/offline | COADA-BLOCATA (60) | Fix-CoadaPrintare |
| Retea instabila | >= 5 deconectari/erori (WLAN 8003, NDIS, Dhcp-Client, NetworkProfile) in 60 min | RETEA-INSTABILA (55) | Fix-Retea, AP/switch |
| PC suprasolicitat acum | CPU > 90% sau RAM liber < 10% | RESURSE (55) | procesul cel mai mare |
| Imprimanta offline | Win32_Printer WorkOffline / stare offline | IMPRIMANTA-OFFLINE (50) | verificare imprimanta |
| Unitati de retea deconectate | unitatile persistente ale utilizatorilor logati + ping la server | UNITATI-RETEA (50) | Fix-UnitatiRetea |
| Serviciu care cade repetat | SCM 7031/7034/7023, acelasi serviciu (fara Spooler) de cel putin 2 ori | SERVICIU-CAZUT (50) | repornire, furnizor |
| GPO care nu se aplica | >= 3 erori GroupPolicy | GPO-ERORI (40) | DC, DNS, ora |
| Restart necesar | restart in asteptare dupa update-uri sau uptime > 14 zile | RESTART-IN-ASTEPTARE (30) | restart planificat |
| Erori fara tipar cunoscut | erori in jurnale care nu se potrivesc niciunei reguli | FARA-TIPAR (20) | CRONOLOGIE, `-Format Json` la IT |
| Date lipsa | niciun tipar, dar unii colectori nu au putut citi | DATE-INCOMPLETE (10) | rulare ca SYSTEM, Event Log/WMI |
| Nimic | nimic anormal in jurnale | NIMIC-ANORMAL (0) | verificari fizice (alimentare, cabluri, monitor, imprimanta) |

| NU detecteaza | De ce / ce sa faci |
|---|---|
| Defecte fizice fara urma in jurnale (monitor, cablu video, tastatura, mouse, imprimanta fara hartie) | nu exista eveniment; verdictul "nimic anormal" cere verificarile fizice |
| Erori interne ale aplicatiilor medicale care nu scriu in jurnalele Windows (loguri proprii) | se vad doar caderile (1000/1002/1026) si serviciile lor |
| Probleme pe server (print server, server de fisiere, DC) sau in reteaua din spatele gateway-ului | se vad doar efectele pe PC; Analyze-Fleet arata ca mai multe PC-uri au acelasi server |
| Lentoare din trecut | CPU/RAM sunt masurate doar ACUM (fara istoric de contoare) |
| Supraincalzire, ventilator, baterie CMOS, UPS | fara senzori; se vad doar efectele (41, ora sarita) |
| Malware | treaba GravityZone |
| Sursa blocarii unui cont de domeniu | 4740 se scrie pe DC; pe PC se vad doar 4625 (cu 0xC0000234 = cont blocat) |
| Imprimantele si unitatile mapate doar in sesiunea utilizatorului (conexiuni per utilizator) | SYSTEM vede imprimantele locale/ale masinii si unitatile persistente din registru, nu starea din sesiunea utilizatorului |
| Evenimente mai vechi decat jurnalul (jurnal mic, suprascris) sau decat fereastra `-Ore` | mareste `-Ore`; marimea jurnalelor se configureaza prin GPO |
| Esecuri de logon daca politica de audit nu le inregistreaza | auditul "Logon" (succes/esec) trebuie activ prin GPO |
| Placile de retea cu ID-uri proprii de "link down" (driverul producatorului) | doar NDIS 10400 (resetarea placii) si NetworkProfile 10001 (retea pierduta) |
| Opririle normale (cu 1074: utilizator, update) | apar in CRONOLOGIE, dar nu sunt "cauza" |

Zgomot ignorat intentionat (observat la rularea pe un Windows real):

- erorile de pornire/oprire ale serviciilor din `ServiciiIgnorate` (`rules\ItaReguli.psd1`: updatere, pornire la cerere)
  sunt avertismente, nu erori: nu pot declansa singure REGRESIE-UPDATE sau FARA-TIPAR;
- autentificarile conturilor virtuale `DWM-n` / `UMFD-n` (SID `S-1-5-90-*` / `S-1-5-96-*`), scrise la fiecare pornire;
- un gateway care nu raspunde la ping cand serverul DNS raspunde (ping blocat de firewall).

## Surse de evenimente si marcajul NEVERIFICAT

Toate sursele sunt intr-un singur tabel, `Get-ItaSursa` din `lib\Ita.Collectors.ps1`. Campurile se extrag din
`Properties` (pozitionale, independente de limba Windows), nu din textul mesajului.

| Categorie | Jurnal | Provider | ID / nivel | Stare |
|---|---|---|---|---|
| Restart | System | Microsoft-Windows-Kernel-Power | 41 | verificat |
| Restart | System | EventLog | 6005, 6006, 6008 | verificat |
| Restart | System | User32 | 1074 | verificat |
| Restart | System | Microsoft-Windows-WER-SystemErrorReporting (BugCheck) | 1001 | verificat |
| Aplicatii | Application | Application Error / Application Hang / .NET Runtime / Windows Error Reporting | 1000 / 1002 / 1026 / 1001 | verificat |
| Servicii | System | Service Control Manager | 7000, 7009, 7023, 7031, 7034 | verificat |
| Imprimare | Microsoft-Windows-PrintService/Admin | (toti) | nivel Critical/Error/Warning | verificat |
| Retea | System | Tcpip | 4199 | verificat |
| Retea | System | Microsoft-Windows-Dhcp-Client | nivel Critical/Error/Warning | **NEVERIFICAT** |
| Retea | Microsoft-Windows-WLAN-AutoConfig/Operational | Microsoft-Windows-WLAN-AutoConfig | 8003 | verificat |
| Retea | System | Microsoft-Windows-NDIS | 10400 | verificat |
| Retea | Microsoft-Windows-NetworkProfile/Operational | Microsoft-Windows-NetworkProfile | 10001 | verificat |
| Disc | System | disk | 7, 51, 153 | verificat |
| Disc | System | driverul miniport (storahci, stornvme, iaStor...) | 129 | **NEVERIFICAT** |
| Disc | System | Ntfs | 55, 98 | verificat |
| Instalari | Application | MsiInstaller | 11707, 11724 | verificat |
| Instalari | System | Microsoft-Windows-WindowsUpdateClient | 19, 20 | verificat |
| Instalari | System | Microsoft-Windows-UserPnp | 20001 | verificat |
| Instalari | System | Service Control Manager | 7045 | verificat |
| Dispozitive | Microsoft-Windows-Kernel-PnP/Configuration | Microsoft-Windows-Kernel-PnP | 400, 410 | verificat |
| Cont | Security | Microsoft-Windows-Security-Auditing | 4624 (LogonType 2, 7, 10), 4625, 4740 | verificat |
| Ora | System | Microsoft-Windows-Kernel-General | 1 | verificat |
| GPO | System | Microsoft-Windows-GroupPolicy | nivel Critical/Error/Warning | verificat |

Cum s-a verificat: jobul CI (`.github/workflows/itajutor.yml`) ruleaza pe un Windows real (Windows Server 2025, Windows
PowerShell 5.1) `tools\Test-ItaProviders.ps1 -Sabloane`. Rezultat: toate jurnalele si toti providerii exista, toate
ID-urile din manifeste exista (0 probleme), iar sabloanele (numele si ordinea campurilor `Properties`) corespund
indecsilor folositi in `lib\Ita.Normalize.ps1`, inclusiv versiunile noi ale sabloanelor (campuri adaugate la coada).
Providerii clasici fara manifest (EventLog, disk, Tcpip, MsiInstaller, .NET Runtime) nu isi pot lista ID-urile; pentru
ei, "verificat" inseamna ID-urile documentate de Microsoft. Windows 10/11 au aceleasi componente, dar nu au fost rulate.

**NEVERIFICAT** (ramase: Dhcp-Client si 129 de la driverul miniport, unde providerul sau ID-urile variaza) = sursa e
marcata in cod cu `Verificat = $false` si cu comentariul `# NEVERIFICAT` la capatul liniei (in PowerShell comentariul
este `#`; `//` din cerinta nu ar fi cod valid). Un test de calitate verifica faptul ca fiecare sursa `Verificat = $false`
poarta marcajul. Pe un PC din spital, ca administrator:

```powershell
.\tools\Test-ItaProviders.ps1              # jurnal existent/activ, provider prezent, ID-uri in manifest
.\tools\Test-ItaProviders.ps1 -Sabloane    # plus numele campurilor din sabloane, cu indexul lor
```

Dupa confirmare, schimba `Verificat = $false` in `$true` si sterge `# NEVERIFICAT` de pe linie.

## Regula noua in 5 minute

Exemplu: "acelasi update Windows esueaza de cel putin 2 ori".

**1. Regula** (in `rules\ItaReguli.psd1`, in lista `Reguli = @( ... )`):

```powershell
        @{
            Id           = 'UPDATE-ESUAT'
            Scor         = 45
            Conditii     = @(
                @{ Evenimente = @{ Provider = 'Microsoft-Windows-WindowsUpdateClient'; Id = 20 }; GrupPe = 'Ce'; Minim = 2 }
            )
            Verdict      = 'Update-ul {Grup} esueaza repetat ({Numar} incercari)'
            Actiune      = 'Verifica spatiul pe disc si legatura cu serverul WSUS; ruleaza Fix-Curatare, reporneste PC-ul si reincearca update-ul.'
            Script       = 'Fix-Curatare'
            Cheie        = '{Grup}'
            FlotaIndiciu = 'acelasi update esueaza pe mai multe PC-uri: problema e la update sau la WSUS, nu la PC-uri'
        }
```

| Camp | Rol |
|---|---|
| `Id` | unic, MAJUSCULE-CU-CRATIMA; apare in OneLine si in analiza de flota |
| `Scor` | 0-100; ordinea in top 3 |
| `Conditii` | TOATE clauzele trebuie sa fie adevarate (tipurile de clauze mai jos) |
| `Verdict`, `Actiune` | text romana fara diacritice; `{Camp}` = campurile dovezilor, `{Grup}`, `{Numar}`, `{Ora}` sau orice fapt ACUM |
| `Script` | optional: scriptul Fix-* recomandat |
| `Cheie` | optional: ce identifica problema in flota (aceeasi regula + aceeasi cheie pe mai multe PC-uri = acelasi tipar) |
| `FlotaIndiciu` | optional: ce inseamna cand apare pe mai multe PC-uri |

Clauze (lista completa a campurilor si a faptelor ACUM: comentariul de la inceputul `rules\ItaReguli.psd1`):

| Clauza | Inseamna |
|---|---|
| `@{ Evenimente = <filtru>; Minim = 3 }` | cel putin 3 evenimente |
| `@{ Evenimente = <filtru>; GrupPe = 'App'; Minim = 3 }` | aceeasi valoare a campului de cel putin 3 ori (`{Grup}` = valoarea) |
| `@{ Evenimente = <filtru>; Minim = 5; InMinute = 30 }` | rafala: 5 in orice interval de 30 de minute |
| `@{ Evenimente = <A>; Cu = <B>; InainteMinute = 2; Lipsa = $true }` | A precedat de B in cele 2 minute dinainte (`Lipsa`: A NEprecedat de B) |
| `@{ Evenimente = <A>; Cu = <B>; DupaMinute = 60; DoarNoi = $true }` | A urmat de B in 60 de minute (`DoarNoi`: doar B care nu apareau inainte de A) |
| `@{ Acum = 'DiscSistemLiberProcent'; Sub = 10; Text = '...' }` | fapt din FOTOGRAFIA ACUM: `Sub`, `Peste`, `Egal`; `Text` devine dovada |
| `@{ Oricare = @( <clauza>, <clauza> ) }` | SAU |

Filtru: `@{ Categorie = ...; Provider = ...; Id = 1000, 1002; Severitate = 'Error', 'Critical'; Campuri = @{ App = 'explorer.exe' } }`.
O valoare poate fi un text (cu `*` wildcard), o lista (oricare), `$true`/`$false` sau `@{ Peste = 2 }`, `@{ Sub = 5 }`, `@{ Nu = 'x' }`.

**2. Fixture de test** (`tests\fixtures\reguli\UPDATE-ESUAT.json`): cel putin un caz pozitiv si unul negativ, cu
evenimente brute in formatul `Get-WinEvent` (`T` ora, `Log`, `P` provider, `Id`, `L` nivel 1-4, `Props` = `Properties`
in ordine, optional `Msg`). Optional `Snapshot` (suprascrie fapte ACUM din `tests\fixtures\acum-sanatos.json`) si
`Cheie` (cheia asteptata).

```json
{
 "Regula": "UPDATE-ESUAT",
 "Descriere": "Acelasi update Windows esueaza de cel putin 2 ori",
 "Pc": "ATI-07", "Acum": "2026-12-17T12:00:00", "Ore": 24,
 "Cazuri": [
  { "Nume": "KB5050000 esueaza de 2 ori", "Asteptat": true, "Cheie": "KB5050000",
    "Evenimente": [
     { "T": "2026-12-17T03:00:00", "Log": "System", "P": "Microsoft-Windows-WindowsUpdateClient", "Id": 20, "L": 2,
       "Props": ["0x80070643", "2026-12 Cumulative Update for Windows 10 Version 22H2 (KB5050000)", "{1a2b3c4d-5e6f-4a7b-8c9d-0e1f2a3b4c5d}", 1] },
     { "T": "2026-12-17T09:00:00", "Log": "System", "P": "Microsoft-Windows-WindowsUpdateClient", "Id": 20, "L": 2,
       "Props": ["0x80070643", "2026-12 Cumulative Update for Windows 10 Version 22H2 (KB5050000)", "{1a2b3c4d-5e6f-4a7b-8c9d-0e1f2a3b4c5d}", 1] } ] },
  { "Nume": "o singura incercare esuata", "Asteptat": false,
    "Evenimente": [
     { "T": "2026-12-17T03:00:00", "Log": "System", "P": "Microsoft-Windows-WindowsUpdateClient", "Id": 20, "L": 2,
       "Props": ["0x80070643", "2026-12 Cumulative Update for Windows 10 Version 22H2 (KB5050000)", "{1a2b3c4d-5e6f-4a7b-8c9d-0e1f2a3b4c5d}", 1] } ] }
 ]
}
```

**3. Testeaza**: `powershell -NoProfile -File .\tools\Test-All.ps1`. Testele esueaza daca regula nu are fixture cu caz
pozitiv SI negativ, daca un `{Camp}` ramane necompletat sau daca fisierul de reguli are o cheie gresita (mesaj clar, cu
Id-ul regulii). Apoi semneaza din nou `rules\ItaReguli.psd1` si distribuie-l.

Daca regula are nevoie de un eveniment care nu e colectat inca: adauga o linie in `Get-ItaSursa`
(`lib\Ita.Collectors.ps1`) cu `Verificat = $false` si `# NEVERIFICAT`, iar campurile noi in `lib\Ita.Normalize.ps1`
(din `Properties`, nu din textul mesajului). Asta dureaza mai mult de 5 minute.

## Confidentialitate

Spital = date de pacienti. Regula: ce nu e necesar pentru diagnostic nu se citeste; ce se citeste trece prin
`Protect-ItaText` inainte de a ajunge in orice iesire (Text, Json, OneLine, raportul salvat, mesajele de eroare).

| Intrare | Iesire |
|---|---|
| `C:\Users\ana.pop\Desktop\Pacient Ionescu.pdf` | `<fisier .pdf>` |
| `\\srv-fs01\date\Pacienti\Ionescu Maria\fisa.docx` | `\\srv-fs01\date\<fisier .docx>` |
| `Microsoft Word - Fisa pacient Ionescu Maria.docx` | `Microsoft Word - <fisier .docx>` |
| `maria.ionescu@spital.ro` | `<email>` |
| CNP (13 cifre, prima 1-9) | `<CNP>` |
| `https://portal.spital.ro/pacient?id=...` | `https://portal.spital.ro/<...>` |
| `C:\Windows\System32\spool\drivers\x64\3\hpcpp.dll` | neschimbat (cale de sistem, utila pentru diagnostic) |

- Joburile de tiparire: se cere doar `Name, TimeSubmitted, StatusMask`, niciodata `Document` (test automat).
- Evenimentele PrintService (ex. 307/372 contin numele documentului): sumarul nu include documentul, iar `Raw` este omis.
- Procese: doar nume, CPU si RAM; fara titluri de ferestre si fara linii de comanda.
- `Raw` (mesajul brut, redactat) apare doar cu `-Detaliat`.
- Testele (`tests\Ita.Model.Tests.ps1`, `tests\Ita.Render.Tests.ps1`) folosesc cazuri reale: fixture-urile contin nume de
  pacienti si documente care NU trebuie sa apara in nicio iesire.

## Performanta

- `Get-WinEvent -FilterHashtable` (jurnal, provider, ID, nivel, `StartTime`) filtreaza pe server; `-FilterXPath` doar
  pentru 4624 (LogonType). Niciodata `Get-EventLog`, niciodata `Where-Object` pe tot jurnalul. `MaxEvents` pe fiecare sursa.
- Cei 12 colectori ruleaza in paralel (RunspacePool), fiecare cu bugetul lui (8-12 s) si cu un termen global de 30 s;
  colectorul lent e oprit si raportat (`oprit: depasit bugetul`), cel care esueaza apare ca `indisponibil`, restul
  raportului ramane valid. `-Detaliat` afiseaza timpul fiecarui colector.
- CIM cu `-OperationTimeoutSec`, ping cu timeout de 1 s, `w32tm` cu timeout (procesul e oprit).

## Semnare Authenticode si exceptia GravityZone

Codul este clar si comentat, fara obfuscare, fara `-EncodedCommand`, fara `Invoke-Expression`, fara descarcari
(verificat automat de `tests\Ita.Quality.Tests.ps1`). Toate fisierele sunt ASCII, deci semnarea nu are probleme de codificare (BOM/ANSI).

**Semnare** (pe PC-ul de build, cu un certificat de Code Signing de la CA-ul intern):

```powershell
$cert = Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert | Where-Object { $_.Subject -like '*ITAjutor*' } | Select-Object -First 1
Get-ChildItem 'C:\Build\ITAjutor\Diagnostic' -Recurse -Include *.ps1, *.psd1 |
    Set-AuthenticodeSignature -Certificate $cert -HashAlgorithm SHA256 -TimestampServer 'http://timestamp.digicert.com'
Get-ChildItem 'C:\Build\ITAjutor\Diagnostic' -Recurse -Include *.ps1, *.psd1 | Get-AuthenticodeSignature |
    Where-Object { $_.Status -ne 'Valid' }        # trebuie sa nu afiseze nimic
```

- Foloseste serverul de timestamp al CA-ului intern daca exista; timestamp-ul pastreaza semnatura valida dupa expirarea
  certificatului.
- Certificatul (partea publica) trebuie sa fie in `Trusted Publishers` si CA-ul in `Trusted Root` pe PC-uri (GPO).
- Politica de executie: `AllSigned` sau `RemoteSigned` merg, scripturile fiind semnate. NEVERIFICAT: daca `AllSigned`
  este impusa prin GPO, verifica pe un PC de test ca MeshCentral poate rula comanda (agentul o poate rula ca fisier
  temporar nesemnat).
- Orice modificare (inclusiv o regula noua) invalideaza semnatura fisierului: semneaza din nou si redistribuie.

**Exceptia GravityZone (Certificate Hash)**: in Control Center, in politica aplicata PC-urilor, Antimalware > Settings >
Custom Exclusions (in consolele noi: Configuration Profiles > Exclusions), adauga o excludere de tip **Certificate
hash** cu amprenta certificatului de semnare (bifeaza modulele oferite de consola, ex. on-access si ATC/IDS). Calea
exacta din meniu, modulele si formatul cerut (SHA-1 sau SHA-256) difera intre versiunile consolei: NEVERIFICAT, confirma
in documentatia Bitdefender a versiunii voastre. Amprentele:

```powershell
$c = (Get-AuthenticodeSignature 'C:\Program Files\ITAjutor\Diagnostic\Invoke-ItaDiagnostic.ps1').SignerCertificate
$c.Thumbprint                                                                                    # SHA-1
[BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($c.RawData)) -replace '-', ''   # SHA-256
```

Excluderea pe certificat (nu pe cale sau pe hash de fisier) ramane valabila cand se schimba regulile, cat timp sunt
semnate cu acelasi certificat; un script nesemnat sau modificat ramane scanat normal.

## Teste

Definitia lui "gata": toate testele Pester trec, PSScriptAnalyzer 0 erori / 0 avertismente, toate fisierele se
parseaza, README la zi.

```powershell
Install-Module Pester -RequiredVersion 5.9.2 -Scope CurrentUser -SkipPublisherCheck   # langa Pester 3.4 din Windows
Install-Module PSScriptAnalyzer -RequiredVersion 1.25.0 -Scope CurrentUser
powershell -NoProfile -File .\tools\Test-All.ps1          # Windows PowerShell 5.1
pwsh -NoProfile -File ./tools/Test-All.ps1                # PowerShell 7 (si pe Linux: sursele Windows sunt simulate)
pwsh -NoProfile -File ./tools/Update-ReadmeExamples.ps1   # dupa o schimbare de iesire: regenereaza exemplele
```

| Fisier | Ce acopera |
|---|---|
| `tests\Ita.Rules.Tests.ps1` | fiecare regula: scenarii pozitive si negative din `tests\fixtures\reguli\*.json` (+ test ca fiecare regula le are), NIMIC-ANORMAL, FARA-TIPAR, ordinea, marginile ferestrei de timp, validarea fisierului de reguli |
| `tests\Ita.Model.Tests.ps1` | redactarea (cazuri reale), ASCII, deduplicarea (200 de evenimente -> o linie) |
| `tests\Ita.Normalize.Tests.ps1` | extragerea campurilor din `Properties` pentru fiecare tip de eveniment |
| `tests\Ita.Collectors.Tests.ps1` | `Get-WinEvent` simulat din fixture-uri: filtre, fereastra de timp, jurnal lipsa/inaccesibil, colector care cade, colector lent oprit de buget, salvarea si pastrarea ultimelor 20 de rapoarte |
| `tests\Ita.Render.Tests.ps1` | Text <= 60 linii, ordinea sectiunilor, Json valid, OneLine, 500 de evenimente, nicio data de pacient in iesire |
| `tests\Ita.Fleet.Tests.ps1` | Analyze-Fleet: citirea textului lipit, tipare (cauza, resursa, server, val in timp), sectii, cazuri izolate |
| `tests\Ita.Quality.Tests.ps1` | parser, sintaxa si parametri doar din 5.1, ASCII fara BOM, comenzi interzise, retea doar ping/DNS, marcaje NEVERIFICAT, PSScriptAnalyzer |

Avertismentele PSScriptAnalyzer ramase sunt suprimate punctual, cu justificare in cod (`SuppressMessageAttribute`)
sau in `tests\PSScriptAnalyzerSettings.Tests.psd1` (doar pentru teste: stub-uri pentru `Mock`, variabile folosite in
`BeforeDiscovery`/`-ForEach`).

## Limitari cunoscute

- Logica e testata cu evenimente simulate (fixture-uri); suita si instrumentul au rulat pe Windows PowerShell 5.1 real
  doar in CI (Windows Server 2025, masina virtuala), nu pe un Windows 10/11 din spital. Primul pas la instalare:
  `tools\Test-ItaProviders.ps1 -Sabloane` si o rulare manuala pe 2-3 PC-uri.
- SYSTEM nu vede conexiunile de imprimanta per utilizator si nici starea unitatilor mapate in sesiunea utilizatorului;
  unitatile se citesc din registru (persistente) si se testeaza cu ping la server.
- Ping-ul poate fi blocat de firewall. Pentru gateway: daca serverul DNS raspunde, reteaua e considerata functionala
  ("ping blocat?"), fara verdict RETEA-ACUM. Pentru serverele unitatilor mapate nu exista alt test (fara retea in afara
  de ping/DNS): un server care ignora ping-ul apare "NU RASPUNDE" (UNITATI-RETEA); confirma din Explorer.
- USB-SUSPECT: dispozitivele USB enumerate la pornire pot aparea langa un 41; verifica daca dispozitivul e nou.
- Separatorul zecimal din FOTOGRAFIE ACUM urmeaza limba sistemului (ex. `0,2 s` pe Windows in romana).
- Textul `w32tm` este localizat: decalajul se citeste din numarul cu semn urmat de `s` (zecimale cu `.` sau `,`), sursa
  de timp doar daca este un nume de gazda ("Local CMOS Clock" = fara sursa de domeniu, decalaj netestat).

## Presupuneri

- PC-urile au Windows PowerShell 5.1 si .NET Framework 4.x (implicit in Windows 10/11); MeshAgent ruleaza ca SYSTEM.
- Instrumentul se instaleaza in `C:\Program Files\ITAjutor\Diagnostic\`; rapoartele in `C:\ProgramData\ITAjutor\diagnostic\`.
- Jurnalul Security este citibil ca SYSTEM, iar auditul de logon (succes/esec) este activ prin GPO.
- Scripturile `Fix-*` exista deja in kit-ul ITAjutor; diagnosticul doar le recomanda.
- Sectia unui PC este prefixul numelui (`ATI-07` -> `ATI`); altfel se da `-SectieRegex`.
- "Ultimele N ore" = de acum inapoi, ora locala a PC-ului; un salt de ora in fereastra este semnalat (ORA-SARITA).
- Un eveniment de oprire Kernel-Power 41 cu BugcheckCode 0 si fara 1074 in 2 minute = oprire fara shutdown (curent,
  buton, blocare); cu BugcheckCode diferit de 0 = ecran albastru.
- Marcajul `// NEVERIFICAT` din cerinta este scris `# NEVERIFICAT` (sintaxa PowerShell) si apare si in acest README.
