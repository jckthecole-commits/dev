# ITAjutor Diagnostic - model comun, redactare date personale, deduplicare.
# Compatibil Windows PowerShell 5.1. Fisier doar ASCII.

function Get-ItaVersiune {
    [CmdletBinding()]
    [OutputType([string])]
    param()
    '1.0.0'
}

function ConvertTo-ItaAscii {
    # Diacritice romanesti -> litere de baza; restul non-ASCII -> '?'. Iesirea ramane lizibila in orice consola.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(ValueFromPipeline)][AllowNull()][AllowEmptyString()][string]$Text)
    process {
        if ([string]::IsNullOrEmpty($Text)) { return '' }
        $sb = New-Object System.Text.StringBuilder
        foreach ($ch in $Text.Normalize([Text.NormalizationForm]::FormD).ToCharArray()) {
            $cod = [int]$ch
            if ($cod -lt 128) { [void]$sb.Append($ch); continue }
            if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -eq [Globalization.UnicodeCategory]::NonSpacingMark) { continue }
            switch ($cod) {
                { $_ -in 0x2013, 0x2014, 0x2212 } { [void]$sb.Append('-'); break }
                { $_ -in 0x201C, 0x201D, 0x201E, 0x00AB, 0x00BB } { [void]$sb.Append('"'); break }
                { $_ -in 0x2018, 0x2019, 0x201A } { [void]$sb.Append("'"); break }
                { $_ -in 0x00A0, 0x2007, 0x202F } { [void]$sb.Append(' '); break }
                0x2026 { [void]$sb.Append('...'); break }
                default { [void]$sb.Append('?') }
            }
        }
        $sb.ToString()
    }
}

function Protect-ItaText {
    # Redacteaza date care pot identifica pacienti/utilizatori: cai de fisiere (nume de documente),
    # e-mailuri, CNP (13 cifre), nume de documente fara cale, parametrii din URL-uri.
    # Principiu: mai bine prea mult redactat decat o scurgere. Idempotenta: Protect(Protect(x)) = Protect(x).
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(ValueFromPipeline)][AllowNull()][AllowEmptyString()][string]$Text)
    process {
        if ([string]::IsNullOrEmpty($Text)) { return '' }
        $docExt = '^(pdf|docx?|docm|dotx?|xlsx?|xlsm|xlsb|pptx?|rtf|odt|ods|odp|txt|csv|jpe?g|png|bmp|gif|tiff?|heic|msg|eml|pst|ost|dcm|zip|rar|7z|html?|xps|oxps|xml|json|mp4|avi|wav|mp3)$'
        $exeExt = '^(exe|dll|sys|inf|msi|ocx|drv|cpl|scr|com|bat|cmd|ps1|vbs|cat)$'
        $sistem = '(?i)^(?:[A-Z]:|\\Device\\HarddiskVolume\d+)\\(?:Windows|Program Files|Program Files \(x86\)|ProgramData\\Microsoft|ProgramData\\ITAjutor)\\'
        $sfarsit = '(?=\.?(?:\s|$)|["''),;\]:])'
        $t = $Text

        # 1. URL: pastram doar schema + host (calea si parametrii pot contine id-uri de pacient).
        $t = [regex]::Replace($t, '(?i)\b((?:https?|ftp)://[^/\s"<>]+)/(?!<\.\.\.>)[^\s"<>]*', '$1/<...>')

        # 2. Cai UNC: pastram \\server\share (util la diagnostic), redactam restul.
        $evalUnc = {
            param($m)
            $baza = '\\' + $m.Groups[1].Value + '\' + $m.Groups[2].Value
            $rest = $m.Groups[3].Value
            if (-not $rest) { return $baza }
            $x = [regex]::Match($rest, '(?i)\.([A-Z0-9]{1,6})' + $sfarsit)
            if (-not $x.Success) { return $baza + '\<cale>' }
            $ext = $x.Groups[1].Value.ToLowerInvariant()
            $cale = $rest.Substring(0, $x.Index + $x.Length)
            $coada = $rest.Substring($x.Index + $x.Length)
            if ($ext -match $exeExt) { return $baza + '\<cale>\' + $cale.Substring($cale.LastIndexOf('\') + 1) + $coada }
            $baza + '\<fisier .' + $ext + '>' + $coada
        }.GetNewClosure()
        # Coada de dupa fisier ramane neprelucrata in potrivire: repetam ca sa prindem si urmatoarea cale UNC de pe rand.
        # (Fara apel recursiv: o functie nu e vizibila din .GetNewClosure() cand biblioteca e incarcata in scope de script.)
        for ($i = 0; $i -lt 5; $i++) {
            $nou = [regex]::Replace($t, '\\\\([^\\/\s"<>|]+)\\([^\\/\s"<>|]+)(\\[^"<>|\r\n]+)?', [Text.RegularExpressions.MatchEvaluator]$evalUnc)
            if ($nou -eq $t) { break }
            $t = $nou
        }

        # 3. Cai locale cu extensie: cele de sistem (C:\Windows, Program Files) raman, restul devin <fisier .ext>.
        $evalCale = {
            param($m)
            $cale = $m.Value
            $ext = $m.Groups[1].Value.ToLowerInvariant()
            if ($cale -match $sistem -and $ext -notmatch $docExt) { return $cale }
            if ($ext -match $exeExt) { return '<cale>\' + $cale.Substring($cale.LastIndexOf('\') + 1) }
            '<fisier .' + $ext + '>'
        }.GetNewClosure()
        $rxCale = '(?i)(?:\b[A-Z]:|\\Device\\HarddiskVolume\d+)\\(?:[^\\/:*?"<>|\r\n]*?\\)*?[^\\/:*?"<>|\r\n]*?\.([A-Z0-9]{1,6})' + $sfarsit
        $t = [regex]::Replace($t, $rxCale, [Text.RegularExpressions.MatchEvaluator]$evalCale)

        # 4. Orice alta cale locale (foldere, fara extensie) in afara celor de sistem -> <cale> (pana la capat de rand).
        $t = [regex]::Replace($t, '(?i)(?:\b[A-Z]:|\\Device\\HarddiskVolume\d+)\\(?!(?:Windows|Program Files|Program Files \(x86\)|ProgramData\\Microsoft|ProgramData\\ITAjutor)\\)[^"<>|\r\n]*', '<cale>')

        # 5. E-mail si CNP (13 cifre izolate, prima 1-9).
        $t = [regex]::Replace($t, '(?i)\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b', '<email>')
        $t = [regex]::Replace($t, '(?<!\d)[1-9]\d{12}(?!\d)', '<CNP>')

        # 6. Nume de documente fara cale ("Pacient Ionescu.pdf"): pana la 4 cuvinte inaintea extensiei.
        $evalDoc = { param($m) '<fisier .' + $m.Groups[1].Value.ToLowerInvariant() + '>' }
        $rxDoc = '(?i)(?<![\w\\/<.\-])(?:[\w\-.,()&''+]+ ){0,3}[\w\-.,()&''+]+\.(pdf|docx?|docm|xlsx?|xlsm|pptx?|rtf|odt|ods|txt|csv|jpe?g|png|bmp|tiff?|heic|msg|eml|dcm|xps)\b'
        $t = [regex]::Replace($t, $rxDoc, [Text.RegularExpressions.MatchEvaluator]$evalDoc)
        $t
    }
}

function Protect-ItaValoare {
    # Aplica Protect-ItaText + ASCII recursiv pe un obiect (hashtable / PSCustomObject / lista) inainte de serializare.
    [CmdletBinding()]
    param([AllowNull()]$Valoare)
    if ($null -eq $Valoare) { return $null }
    if ($Valoare -is [string]) { return (ConvertTo-ItaAscii (Protect-ItaText $Valoare)) }
    if ($Valoare -is [datetime]) { return $Valoare.ToString('yyyy-MM-ddTHH:mm:ss', [Globalization.CultureInfo]::InvariantCulture) }
    if ($Valoare -is [System.Collections.IDictionary]) {
        # Hashtable: chei sortate, ca JSON-ul sa fie identic intre rulari (ordinea unui hashtable variaza); [ordered] isi pastreaza ordinea.
        $chei = @($Valoare.Keys)
        if ($Valoare -is [hashtable]) { $chei = @($chei | Sort-Object) }
        $h = [ordered]@{}
        foreach ($k in $chei) { $h[[string]$k] = Protect-ItaValoare $Valoare[$k] }
        return $h
    }
    if ($Valoare -is [System.Management.Automation.PSCustomObject]) {
        $h = [ordered]@{}
        foreach ($p in $Valoare.PSObject.Properties) { $h[$p.Name] = Protect-ItaValoare $p.Value }
        return $h
    }
    if ($Valoare -is [System.Collections.IEnumerable]) { return , @(foreach ($x in $Valoare) { Protect-ItaValoare $x }) }
    $Valoare
}

function ConvertTo-ItaNumar {
    # Numar din valoare de eveniment: int, uint, '0xC000006D', 'c0000005', '42', $true. Esec -> 0.
    [CmdletBinding()]
    [OutputType([long])]
    param([AllowNull()]$Valoare)
    if ($null -eq $Valoare) { return [long]0 }
    if ($Valoare -is [bool]) { if ($Valoare) { return [long]1 } else { return [long]0 } }
    $s = ([string]$Valoare).Trim()
    try {
        if ($s -match '^(?i)0x([0-9a-f]+)$') { return [Convert]::ToInt64($matches[1], 16) }
        if ($s -match '^-?\d+$') { return [long]$s }
        if ($s -match '^-?\d+\.\d+$') { return [long][double]::Parse($s, [Globalization.CultureInfo]::InvariantCulture) }
        if ($s -match '^(?i)[0-9a-f]{8}$') { return [Convert]::ToInt64($s, 16) }
    } catch { Write-Verbose "Numar invalid: $s" }
    [long]0
}

function Format-ItaHex {
    # Coduri de stare/exceptie in forma unica 0xC000006D (din uint32 sau din text).
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()]$Valoare)
    if ($null -eq $Valoare -or [string]$Valoare -eq '') { return '' }
    $n = ConvertTo-ItaNumar $Valoare
    if ($n -eq 0 -and [string]$Valoare -notmatch '^(0x)?0+$') { return [string]$Valoare }
    '0x{0:X8}' -f ($n -band 0xFFFFFFFFL)
}

function ConvertTo-ItaDate {
    # Ora evenimentului: DateTime (Get-WinEvent, pwsh 7 JSON) sau text ISO (fixture in PS 5.1).
    [CmdletBinding()]
    param([AllowNull()]$Valoare)
    if ($null -eq $Valoare) { return $null }
    if ($Valoare -is [datetime]) { return $Valoare }
    $d = [datetime]::MinValue
    $stil = [Globalization.DateTimeStyles]::AllowWhiteSpaces
    if ([datetime]::TryParse([string]$Valoare, [Globalization.CultureInfo]::InvariantCulture, $stil, [ref]$d)) { return $d }
    $null
}

function ConvertTo-ItaEvent {
    # Constructorul MODELULUI COMUN. Orice text ajunge aici redactat si ASCII.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][datetime]$Time,
        [Parameter(Mandatory)][string]$Category,
        [ValidateSet('Info', 'Warn', 'Error', 'Critical')][string]$Severity = 'Info',
        [string]$Provider = '',
        [int]$Id = 0,
        [string]$Summary = '',
        [hashtable]$Campuri = @{},
        [AllowNull()][string]$Raw
    )
    $s = ConvertTo-ItaAscii (Protect-ItaText (($Summary -replace '\s+', ' ').Trim()))
    if ($s.Length -gt 160) { $s = $s.Substring(0, 157) + '...' }
    foreach ($k in @($Campuri.Keys)) {
        if ($Campuri[$k] -is [string]) { $Campuri[$k] = ConvertTo-ItaAscii (Protect-ItaText $Campuri[$k]) }
    }
    $rawOut = $null
    if ($Raw) { $rawOut = ConvertTo-ItaAscii (Protect-ItaText $Raw) }
    [pscustomobject]@{
        Time     = $Time
        Category = $Category
        Severity = $Severity
        Provider = $Provider
        Id       = $Id
        Summary  = $s
        Count    = 1
        First    = $Time
        Last     = $Time
        Campuri  = $Campuri
        Raw      = $rawOut
    }
}

function Get-ItaRangSeveritate {
    [CmdletBinding()]
    [OutputType([int])]
    param([string]$Severity)
    switch ($Severity) { 'Critical' { 4 } 'Error' { 3 } 'Warn' { 2 } default { 1 } }
}

function Merge-ItaEveniment {
    # Deduplicare: acelasi Provider + Id + mesaj normalizat (cifre -> #) => o linie cu Count, First, Last.
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Evenimente = @())
    $grupuri = [ordered]@{}
    foreach ($e in ($Evenimente | Sort-Object Time, Provider, Id, Summary)) {
        $cheie = '{0}|{1}|{2}' -f $e.Provider, $e.Id, (($e.Summary.ToLowerInvariant() -replace '\d+', '#') -replace '\s+', ' ')
        if (-not $grupuri.Contains($cheie)) { $grupuri[$cheie] = $e.PSObject.Copy(); continue }
        $g = $grupuri[$cheie]
        $g.Count += $e.Count
        if ($e.First -lt $g.First) { $g.First = $e.First }
        if ($e.Last -ge $g.Last) { $g.Last = $e.Last; $g.Time = $e.Time; $g.Summary = $e.Summary }
        if ((Get-ItaRangSeveritate $e.Severity) -gt (Get-ItaRangSeveritate $g.Severity)) { $g.Severity = $e.Severity }
    }
    @($grupuri.Values)
}
