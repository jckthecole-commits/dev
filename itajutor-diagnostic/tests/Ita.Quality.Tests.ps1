# Pester 5: calitate - parser, ASCII, compatibilitate Windows PowerShell 5.1, comenzi interzise (GravityZone),
# functii inexistente, PSScriptAnalyzer.

BeforeDiscovery {
    $root = Split-Path -Parent $PSScriptRoot
    # Filtru dupa extensie, nu -Include: Windows PowerShell 5.1 ignora -Include impreuna cu -LiteralPath.
    $scripturi = @(Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object { $_.Extension -in '.ps1', '.psd1' } | ForEach-Object { @{ Cale = $_.FullName; Nume = $_.FullName.Substring($root.Length + 1) } })
}

BeforeAll {
    $script:root = Split-Path -Parent $PSScriptRoot
    function Get-Ast {
        param([string]$Cale)
        $tok = $null; $err = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($Cale, [ref]$tok, [ref]$err)
        [pscustomobject]@{ Ast = $ast; Erori = @($err); Tokeni = @($tok) }
    }
    $script:toate = @(Get-ChildItem -LiteralPath $script:root -Recurse -File | Where-Object { $_.Extension -in '.ps1', '.psd1' })
    $script:eTest = { param($f) $f.FullName.Substring($script:root.Length) -match '^[\\/]tests[\\/]' }
    $script:livrate = @($script:toate | Where-Object { -not (& $script:eTest $_) })
}

Describe 'Parser PowerShell: <Nume>' -ForEach $scripturi {
    It 'se parseaza fara erori' {
        $r = Get-Ast $Cale
        $r.Erori.Count | Should -Be 0 -Because (($r.Erori | ForEach-Object { "$($_.Extent.StartLineNumber): $($_.Message)" }) -join '; ')
    }
    It 'nu foloseste sintaxa PowerShell 7 (ternar, ??, ?., &&/||, clase, -Parallel)' {
        $ast = (Get-Ast $Cale).Ast
        $gasite = @($ast.FindAll({
                    param($n)
                    $t = $n.GetType().Name
                    if ($t -in 'TernaryExpressionAst', 'PipelineChainAst', 'TypeDefinitionAst') { return $true }
                    if ($t -eq 'BinaryExpressionAst' -and [string]$n.Operator -eq 'QuestionQuestion') { return $true }
                    if ($t -eq 'AssignmentStatementAst' -and [string]$n.Operator -eq 'QuestionQuestionEquals') { return $true }
                    if ($t -in 'MemberExpressionAst', 'InvokeMemberExpressionAst' -and $n.PSObject.Properties['NullConditional'] -and $n.NullConditional) { return $true }
                    if ($t -eq 'CommandAst' -and $n.GetCommandName() -in 'ForEach-Object', 'foreach', '%' -and @($n.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandParameterAst] -and $_.ParameterName -like 'Parallel' }).Count) { return $true }
                    $false
                }, $true))
        $gasite.Count | Should -Be 0 -Because (($gasite | ForEach-Object { "linia $($_.Extent.StartLineNumber): $($_.Extent.Text)" }) -join '; ')
    }
    It 'nu foloseste parametri aparuti dupa 5.1 (-AsHashtable, -AsByteStream, -Top, -TimeoutSeconds, Join-Path cu 3 parti) si nici -Include cu -LiteralPath (ignorat in 5.1)' {
        $ast = (Get-Ast $Cale).Ast
        $noi = @{ 'ConvertFrom-Json' = 'AsHashtable', 'Depth'; 'Get-Content' = @('AsByteStream'); 'Set-Content' = @('AsByteStream'); 'Sort-Object' = 'Top', 'Bottom', 'Stable'; 'Test-Connection' = 'TimeoutSeconds', 'TargetName'; 'Join-Path' = @('AdditionalChildPath'); 'Select-Object' = @('CaseInsensitive'); 'Get-Date' = @('AsUTC'); 'Import-PowerShellDataFile' = @('SkipLimitCheck') }
        $gasite = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | Where-Object {
                $c = $_.GetCommandName()
                $param = @($_.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandParameterAst] } | ForEach-Object { $_.ParameterName })
                ($c -and $noi.ContainsKey($c) -and @($param | Where-Object { $noi[$c] -contains $_ }).Count) -or
                ($c -eq 'Join-Path' -and @($_.CommandElements | Select-Object -Skip 1 | Where-Object { $_ -isnot [System.Management.Automation.Language.CommandParameterAst] }).Count -gt 2) -or
                ($c -in 'Get-ChildItem', 'gci', 'dir', 'ls' -and $param -contains 'LiteralPath' -and $param -contains 'Include')
            })
        $gasite.Count | Should -Be 0 -Because (($gasite | ForEach-Object { "linia $($_.Extent.StartLineNumber): $($_.Extent.Text)" }) -join '; ')
    }
}

Describe 'Fisiere text: doar ASCII (Windows PowerShell 5.1 citeste fisierele fara BOM ca ANSI)' {
    It 'toate fisierele sursa, regulile, fixture-urile si documentatia sunt ASCII, fara BOM' {
        $text = @(Get-ChildItem -LiteralPath $script:root -Recurse -File | Where-Object { $_.Extension -in '.ps1', '.psd1', '.json', '.md', '.txt', '.yml' })
        $text.Count | Should -BeGreaterThan 20
        $rele = foreach ($f in $text) {
            $b = [System.IO.File]::ReadAllBytes($f.FullName)
            for ($i = 0; $i -lt $b.Length; $i++) {
                $x = $b[$i]
                if (($x -lt 0x20 -and $x -notin 9, 10, 13) -or $x -gt 0x7E) { "$($f.Name): octet 0x{0:X2} la pozitia $i" -f $x; break }
            }
        }
        @($rele).Count | Should -Be 0 -Because (@($rele) -join '; ')
    }
}

Describe 'Securitate si GravityZone: fara comenzi suspecte in cod' {
    It 'fara Invoke-Expression, -EncodedCommand, descarcari web, Base64, Add-Type, Get-EventLog' {
        $interzise = 'Invoke-Expression', 'iex', 'Invoke-WebRequest', 'iwr', 'curl', 'wget', 'Invoke-RestMethod', 'irm', 'Start-BitsTransfer', 'Get-EventLog', 'Add-Type', 'Set-ExecutionPolicy', 'Invoke-Command', 'New-PSSession', 'Enter-PSSession', 'Start-Process'
        $metode = 'DownloadString', 'DownloadFile', 'DownloadData', 'UploadString', 'FromBase64String', 'Load', 'LoadFrom', 'LoadFile'
        $tipuri = 'Net.WebClient', 'System.Net.WebClient', 'Net.Http.HttpClient', 'System.Net.Http.HttpClient', 'Net.Sockets.TcpClient', 'System.Net.Sockets.TcpClient', 'Reflection.Assembly', 'System.Reflection.Assembly'
        $gasite = foreach ($f in $script:toate | Where-Object { $_.Name -ne 'Ita.Quality.Tests.ps1' }) {
            $r = Get-Ast $f.FullName
            foreach ($n in $r.Ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.CommandAst] }, $true)) {
                if ($interzise -contains $n.GetCommandName()) { "$($f.Name):$($n.Extent.StartLineNumber) comanda $($n.GetCommandName())" }
            }
            foreach ($n in $r.Ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.InvokeMemberExpressionAst] }, $true)) {
                if ($metode -contains [string]$n.Member.Value) { "$($f.Name):$($n.Extent.StartLineNumber) metoda $($n.Member.Value)" }
            }
            foreach ($n in $r.Ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.TypeExpressionAst] -or $x -is [System.Management.Automation.Language.TypeConstraintAst] }, $true)) {
                if ($tipuri -contains $n.TypeName.FullName) { "$($f.Name):$($n.Extent.StartLineNumber) tip $($n.TypeName.FullName)" }
            }
            foreach ($t in $r.Tokeni | Where-Object { $_.Kind -in 'StringLiteral', 'StringExpandable', 'Generic', 'HereStringLiteral', 'HereStringExpandable' }) {
                if ($t.Text -match '(?i)-(EncodedCommand|enc|e)\s+[A-Za-z0-9+/=]{20,}|New-Object\s+(System\.)?Net\.WebClient') { "$($f.Name):$($t.Extent.StartLineNumber) text $($t.Text)" }
            }
        }
        @($gasite).Count | Should -Be 0 -Because (@($gasite) -join '; ')
    }
    It 'reteaua e folosita doar pentru ping si DNS local (Test-ItaPing, Test-ItaDnsServer)' {
        $gasite = foreach ($f in $script:livrate) {
            $r = Get-Ast $f.FullName
            foreach ($n in $r.Ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.TypeExpressionAst] -or ($x -is [System.Management.Automation.Language.CommandAst] -and $x.GetCommandName() -in 'Resolve-DnsName', 'Test-Connection', 'Test-NetConnection') }, $true)) {
                $txt = $n.Extent.Text
                if ($txt -match '(?i)Net\.|DnsName|Connection') {
                    $fn = $n.Parent
                    while ($fn -and $fn -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) { $fn = $fn.Parent }
                    if (-not $fn -or $fn.Name -notin 'Test-ItaPing', 'Test-ItaDnsServer') { "$($f.Name):$($n.Extent.StartLineNumber) $txt" }
                }
            }
        }
        @($gasite).Count | Should -Be 0 -Because (@($gasite) -join '; ')
    }
    It 'colectorul de imprimare nu cere niciodata proprietatea Document a joburilor' {
        $t = Get-Content -LiteralPath (Join-Path (Join-Path $script:root 'lib') 'Ita.Collectors.ps1') -Raw
        $t | Should -Match 'Win32_PrintJob -Property Name, TimeSubmitted, StatusMask'
    }
}

Describe 'Coerenta' {
    It 'toate functiile *-Ita* apelate sunt definite (fara nume gresite dupa redenumiri)' {
        $definite = @{}
        $apeluri = @()
        foreach ($f in $script:toate) {
            $ast = (Get-Ast $f.FullName).Ast
            foreach ($d in $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) { $definite[$d.Name] = $true }
            foreach ($c in $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.CommandAst] }, $true)) {
                $n = $c.GetCommandName()
                if ($n -and $n -match '^\w+-Ita\w+$') { $apeluri += "$n ($($f.Name):$($c.Extent.StartLineNumber))" }
            }
        }
        $lipsa = @($apeluri | Where-Object { -not $definite.ContainsKey(($_ -split ' ')[0]) })
        $lipsa.Count | Should -Be 0 -Because ($lipsa -join '; ')
    }
    It 'fiecare sursa NEVERIFICATA din cod este marcata si in comentariu' {
        . (Join-Path (Join-Path $script:root 'lib') 'Ita.Collectors.ps1')
        $nev = @(Get-ItaSursa | Where-Object { $_.Verificat -eq $false })
        $nev.Count | Should -BeGreaterThan 0
        $linii = @(Get-Content -LiteralPath (Join-Path (Join-Path $script:root 'lib') 'Ita.Collectors.ps1') | Where-Object { $_ -match '^\s*@\{.*Verificat = \$false' })
        $linii.Count | Should -Be $nev.Count
        foreach ($l in $linii) { $l | Should -Match '# NEVERIFICAT$' }
    }
}

Describe 'PSScriptAnalyzer' {
    BeforeAll {
        $script:arePssa = [bool](Get-Module -ListAvailable -Name PSScriptAnalyzer)
    }
    It 'cod livrat: 0 erori si 0 avertismente (compatibilitate 5.1 inclusa)' {
        if (-not $script:arePssa) { Set-ItResult -Skipped -Because 'PSScriptAnalyzer nu este instalat'; return }
        $setari = Join-Path $script:root 'PSScriptAnalyzerSettings.psd1'
        $r = @(foreach ($f in $script:livrate) { Invoke-ScriptAnalyzer -Path $f.FullName -Settings $setari })
        $r.Count | Should -Be 0 -Because (($r | ForEach-Object { "$($_.RuleName) $(Split-Path -Leaf $_.ScriptPath):$($_.Line) $($_.Message)" }) -join '; ')
    }
    It 'teste: 0 erori si 0 avertismente' {
        if (-not $script:arePssa) { Set-ItResult -Skipped -Because 'PSScriptAnalyzer nu este instalat'; return }
        $setari = Join-Path (Join-Path $script:root 'tests') 'PSScriptAnalyzerSettings.Tests.psd1'
        $r = @(foreach ($f in $script:toate | Where-Object { (& $script:eTest $_) -and $_.Extension -eq '.ps1' }) { Invoke-ScriptAnalyzer -Path $f.FullName -Settings $setari })
        $r.Count | Should -Be 0 -Because (($r | ForEach-Object { "$($_.RuleName) $(Split-Path -Leaf $_.ScriptPath):$($_.Line) $($_.Message)" }) -join '; ')
    }
}
