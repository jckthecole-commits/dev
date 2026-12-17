# Setari PSScriptAnalyzer pentru testele Pester (tests\*.Tests.ps1).
# Excluderi justificate:
#  - PSUseCompatibleCommands: profilul Windows PowerShell 5.1 cunoaste doar Pester 3.4 (inclus in Windows);
#    testele cer Pester 5 instalat explicit, deci Should -BeExactly / It -ForEach apar "necunoscute" (fals pozitiv).
#  - PSUseDeclaredVarsMoreThanAssignments: variabilele din BeforeDiscovery sunt folosite de -ForEach in alt
#    bloc, iar cele din BeforeAll in It; analizorul nu vede legatura (fals pozitiv cunoscut la Pester 5).
#  - PSReviewUnusedParameter: inlocuitorii goi pentru Get-WinEvent/Get-CimInstance (pe Linux) si colectorii de
#    test au parametri doar ca semnatura, pe care Mock o copiaza.
# Sintaxa ramane verificata pentru 5.1: testele trebuie sa ruleze si in Windows PowerShell.
@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @('PSUseCompatibleCommands', 'PSUseDeclaredVarsMoreThanAssignments', 'PSReviewUnusedParameter')
    Rules        = @{
        PSUseCompatibleSyntax = @{
            Enable         = $true
            TargetVersions = @('5.1')
        }
    }
}
