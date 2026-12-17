# ITAjutor Diagnostic - utilitare pentru fixture-uri (teste Pester si generarea exemplelor din README).
# Un fixture contine evenimente brute in forma Get-WinEvent: T (ora locala), Log, P (provider), Id, L (nivel), Props, Msg.

function ConvertTo-ItaHashtable {
    # PSCustomObject (ConvertFrom-Json in PS 5.1 nu are -AsHashtable) -> hashtable recursiv.
    [CmdletBinding()]
    param([AllowNull()]$Obiect)
    if ($null -eq $Obiect) { return $null }
    if ($Obiect -is [System.Management.Automation.PSCustomObject]) {
        $h = @{}
        foreach ($p in $Obiect.PSObject.Properties) { $h[$p.Name] = ConvertTo-ItaHashtable $p.Value }
        return $h
    }
    if ($Obiect -is [array]) { return , @(foreach ($x in $Obiect) { ConvertTo-ItaHashtable $x }) }
    $Obiect
}

function ConvertTo-ItaFakeRecord {
    # Eveniment din fixture -> obiect cu aceleasi proprietati ca EventLogRecord folosite de ITAjutor.
    [CmdletBinding()]
    param([Parameter(Mandatory, ValueFromPipeline)]$Eveniment)
    process {
        $props = @(foreach ($v in @($Eveniment.Props)) { [pscustomobject]@{ Value = $v } })
        if ($null -eq $Eveniment.Props) { $props = @() }
        $nivel = 4
        if ($null -ne $Eveniment.L) { $nivel = [int]$Eveniment.L }
        [pscustomobject]@{
            TimeCreated  = ConvertTo-ItaDate $Eveniment.T
            LogName      = [string]$Eveniment.Log
            ProviderName = [string]$Eveniment.P
            Id           = [int]$Eveniment.Id
            Level        = $nivel
            Message      = [string]$Eveniment.Msg
            Properties   = $props
            MachineName  = 'FIXTURE'
        }
    }
}

function Get-ItaContextFixture {
    # Contextul de normalizare (nume afisat serviciu -> nume scurt, imprimante cunoscute) dintr-un fixture.
    [CmdletBinding()]
    param($Context)
    $ctx = @{ ServiceMap = @{}; Imprimante = @() }
    if ($Context) {
        $c = ConvertTo-ItaHashtable $Context
        if ($c.ServiceMap) { $ctx.ServiceMap = $c.ServiceMap }
        if ($c.Imprimante) { $ctx.Imprimante = @($c.Imprimante) }
    }
    $ctx
}

function Get-ItaFixture {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Cale)
    $j = Get-Content -LiteralPath $Cale -Raw | ConvertFrom-Json
    $ctx = Get-ItaContextFixture $j.Context
    $snap = @{}
    if ($j.Snapshot) { $snap = ConvertTo-ItaHashtable $j.Snapshot }
    $ore = 24
    if ($j.Ore) { $ore = [int]$j.Ore }
    [pscustomobject]@{
        Pc                  = [string]$j.Pc
        Acum                = ConvertTo-ItaDate $j.Acum
        Ore                 = $ore
        Snapshot            = $snap
        Context             = $ctx
        Inregistrari        = @($j.Evenimente | Where-Object { $_ } | ConvertTo-ItaFakeRecord)
        Colectori           = ConvertTo-ItaHashtable $j.Colectori
        JurnaleInaccesibile = @($j.JurnaleInaccesibile | Where-Object { $_ })
        JurnaleLipsa        = @($j.JurnaleLipsa | Where-Object { $_ })
    }
}

function New-ItaEroareWinEvent {
    # Aceleasi FullyQualifiedErrorId ca Get-WinEvent real.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Construieste doar un obiect ErrorRecord in memorie.')]
    param([string]$Id, [string]$Mesaj, [System.Management.Automation.ErrorCategory]$Categorie = 'ObjectNotFound')
    New-Object System.Management.Automation.ErrorRecord -ArgumentList (New-Object System.Exception $Mesaj), "$Id,Microsoft.PowerShell.Commands.GetWinEventCommand", $Categorie, $null
}

function Get-ItaFakeWinEvent {
    # Simuleaza Get-WinEvent peste inregistrarile unui fixture: FilterHashtable (LogName, ProviderName, Id, Level,
    # StartTime) sau LogName + FilterXPath (EventID, LogonType, SystemTime), cel mai nou primul, MaxEvents.
    [CmdletBinding()]
    param($Fixture, [hashtable]$FilterHashtable, [string[]]$LogName, [string]$FilterXPath, [long]$MaxEvents = 0)
    $rec = @($Fixture.Inregistrari)
    $jurnale = @()
    if ($FilterHashtable) {
        $jurnale = @($FilterHashtable.LogName)
        if ($FilterHashtable.ProviderName) { $rec = @($rec | Where-Object { @($FilterHashtable.ProviderName) -contains $_.ProviderName }) }
        if ($FilterHashtable.Id) { $rec = @($rec | Where-Object { @($FilterHashtable.Id) -contains $_.Id }) }
        if ($FilterHashtable.Level) { $rec = @($rec | Where-Object { @($FilterHashtable.Level) -contains $_.Level }) }
        if ($FilterHashtable.StartTime) { $rec = @($rec | Where-Object { $_.TimeCreated -ge $FilterHashtable.StartTime }) }
    }
    else {
        $jurnale = @($LogName)
        $ids = @([regex]::Matches($FilterXPath, 'EventID=(\d+)') | ForEach-Object { [int]$_.Groups[1].Value })
        $tipuri = @([regex]::Matches($FilterXPath, "Data\[@Name='LogonType'\]='(\d+)'") | ForEach-Object { [string]$_.Groups[1].Value })
        $rec = @($rec | Where-Object { $ids -contains $_.Id })
        if ($tipuri.Count -gt 0) { $rec = @($rec | Where-Object { $tipuri -contains [string]@($_.Properties)[8].Value }) }
        $m = [regex]::Match($FilterXPath, "@SystemTime>='([^']+)'")
        if ($m.Success) { $de = ConvertTo-ItaDate $m.Groups[1].Value; $rec = @($rec | Where-Object { $_.TimeCreated -ge $de }) }
    }
    foreach ($j in $jurnale) {
        if (@($Fixture.JurnaleLipsa) -contains $j) { throw (New-ItaEroareWinEvent -Id 'NoMatchingLogsFound' -Mesaj "There is not an event log on the localhost computer that matches `"$j`".") }
        if (@($Fixture.JurnaleInaccesibile) -contains $j) { throw (New-ItaEroareWinEvent -Id 'UnauthorizedAccess' -Mesaj 'Attempted to perform an unauthorized operation.' -Categorie 'PermissionDenied') }
    }
    $rec = @($rec | Where-Object { $jurnale -contains $_.LogName } | Sort-Object TimeCreated -Descending)
    if ($MaxEvents -gt 0) { $rec = @($rec | Select-Object -First $MaxEvents) }
    if ($rec.Count -eq 0) { throw (New-ItaEroareWinEvent -Id 'NoMatchingEventsFound' -Mesaj 'No events were found that match the specified selection criteria.') }
    $rec
}

function Get-ItaColectoriFixture {
    # Starea colectorilor pentru un raport din fixture: toti ok, cu exceptiile declarate in fixture.
    [CmdletBinding()]
    param($Fixture, [object[]]$Evenimente = @())
    foreach ($c in Get-ItaColectorLista) {
        $s = @{ Stare = 'ok'; Ms = 0; Eroare = '' }
        if ($Fixture.Colectori -and $Fixture.Colectori.ContainsKey($c.Nume)) { foreach ($k in $Fixture.Colectori[$c.Nume].Keys) { $s[$k] = $Fixture.Colectori[$c.Nume][$k] } }
        [pscustomobject]@{
            Nume = $c.Nume; Stare = [string]$s.Stare; Ms = [long]$s.Ms
            Numar = @($Evenimente | Where-Object { $_.Category -eq $c.Nume }).Count
            Eroare = [string]$s.Eroare; Avertismente = @()
        }
    }
}

function Get-ItaRaportDinFixture {
    # Raportul complet dintr-un fixture, fara Windows: evenimente brute -> model comun -> reguli -> raport.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Cale, [Parameter(Mandatory)][hashtable]$Reguli, [switch]$Detaliat)
    $fx = Get-ItaFixture -Cale $Cale
    # Un jurnal inaccesibil/lipsa nu produce evenimente, ca pe un PC real.
    $lipsa = @($fx.JurnaleInaccesibile) + @($fx.JurnaleLipsa)
    # Ca in colectorul Servicii: lista de servicii ignorate ajunge la normalizare.
    $fx.Context.ServiciiIgnorate = @($Reguli.ServiciiIgnorate)
    $ev = @($fx.Inregistrari | Where-Object { $lipsa -notcontains $_.LogName } | ConvertFrom-ItaRecord -Context $fx.Context -Detaliat:$Detaliat)
    $col = @(Get-ItaColectoriFixture -Fixture $fx -Evenimente $ev)
    $durata = [long](($col | Measure-Object -Property Ms -Maximum).Maximum) + 350
    ConvertTo-ItaRaport -Evenimente $ev -Acum $fx.Snapshot -Reguli $Reguli -De $fx.Acum.AddHours(-$fx.Ore) -Pana $fx.Acum -Colectori $col -Pc $fx.Pc -DurataMs $durata
}

function Invoke-ItaScenariu {
    # Un caz dintr-un fixture de regula (tests/fixtures/reguli): FOTOGRAFIA sanatoasa + suprascrierile cazului,
    # evenimentele brute normalizate ca pe un PC real -> cauzele gasite de motor.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Cale, [Parameter(Mandatory)][int]$Index, [Parameter(Mandatory)][hashtable]$Reguli, [Parameter(Mandatory)][string]$Baza)
    $j = Get-Content -LiteralPath $Cale -Raw | ConvertFrom-Json
    $caz = @($j.Cazuri)[$Index]
    $acum = ConvertTo-ItaHashtable (Get-Content -LiteralPath $Baza -Raw | ConvertFrom-Json)
    if ($caz.Snapshot) {
        $s = ConvertTo-ItaHashtable $caz.Snapshot
        foreach ($k in @($s.Keys)) { $acum[$k] = $s[$k] }
    }
    $ctx = Get-ItaContextFixture $j.Context
    $ctx.ServiciiIgnorate = @($Reguli.ServiciiIgnorate)
    $pana = ConvertTo-ItaDate $j.Acum
    $ev = @(@($caz.Evenimente) | Where-Object { $_ } | ConvertTo-ItaFakeRecord | ConvertFrom-ItaRecord -Context $ctx)
    [pscustomobject]@{
        Caz        = $caz
        Evenimente = $ev
        Acum       = $acum
        Cauze      = @(Invoke-ItaReguli -Evenimente $ev -Acum $acum -Reguli $Reguli -De $pana.AddHours(-[int]$j.Ore) -Pana $pana)
    }
}
