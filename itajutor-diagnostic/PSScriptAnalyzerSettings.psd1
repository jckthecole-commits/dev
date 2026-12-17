# Setari PSScriptAnalyzer pentru codul livrat (Invoke-ItaDiagnostic.ps1, Analyze-Fleet.ps1, lib\, rules\, tools\).
# Tinta: Windows PowerShell 5.1 pe Windows 10 1809+ (cel mai vechi profil de compatibilitate disponibil).
# Severitatea Information (OutputType nedeclarat, parametri pozitionali la ajutorul intern Get-ItaFapt) nu blocheaza:
# sunt observatii de stil, nu defecte. Erorile si avertismentele trebuie sa fie 0 (exceptiile sunt marcate in cod
# cu SuppressMessageAttribute + Justification).
@{
    Severity = @('Error', 'Warning')
    Rules    = @{
        PSUseCompatibleSyntax   = @{
            Enable         = $true
            TargetVersions = @('5.1')
        }
        PSUseCompatibleCommands = @{
            Enable         = $true
            TargetProfiles = @('win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework')
        }
        PSUseCompatibleTypes    = @{
            Enable         = $true
            TargetProfiles = @('win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework')
        }
    }
}
