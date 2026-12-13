# API contracts: the *shape* of JSON (field names and JSON types), not the values. Dot-source this file.
#
# A shape is:
# - a string of JSON types joined by '|': 'string', 'number', 'boolean', 'null', '[]' (an empty array);
# - an ordered dictionary for an object; a field that only some array items have ends in '?';
# - an ordered dictionary with the single key '[]' for an array, holding the merged shape of its items.
# Object and array shapes can carry '@or' with the primitive types the value can also be (often 'null').

Set-StrictMode -Version 3.0

function Get-JorShapeKind {
    param($Shape)
    if ($Shape -is [string]) { return 'primitive' }
    if ($Shape.Contains('[]')) { return 'array' }
    'object'
}

function Join-JorShapeType {
    param([string[]]$Type)
    (@($Type | Where-Object { $_ } | ForEach-Object { $_ -split '\|' } | Sort-Object -Unique)) -join '|'
}

function Copy-JorShape {
    param($Shape)
    if ($Shape -is [string]) { return $Shape }
    $copy = [ordered]@{}
    foreach ($key in $Shape.Keys) { $copy[$key] = Copy-JorShape $Shape[$key] }
    $copy
}

function ConvertTo-JorShape {
    <#
    .SYNOPSIS
        The shape of a parsed JSON element (System.Text.Json), so that numbers, strings and dates stay what JSON says.
    #>
    param([System.Text.Json.JsonElement]$Element)

    switch ([string]$Element.ValueKind) {
        'Object' {
            $shape = [ordered]@{}
            foreach ($property in @($Element.EnumerateObject()) | Sort-Object -Property Name) {
                $shape[$property.Name] = ConvertTo-JorShape $property.Value
            }
            return $shape
        }
        'Array' {
            $item = $null
            foreach ($child in $Element.EnumerateArray()) {
                $item = Merge-JorShape $item (ConvertTo-JorShape $child) -Optional
            }
            if ($null -eq $item) { return '[]' }
            return [ordered]@{ '[]' = $item }
        }
        'String' { return 'string' }
        'Number' { return 'number' }
        'True' { return 'boolean' }
        'False' { return 'boolean' }
        default { return 'null' }
    }
}

function ConvertFrom-JorJsonShape {
    <#
    .SYNOPSIS
        The shape of a JSON text.
    #>
    param([string]$Json)
    $document = [System.Text.Json.JsonDocument]::Parse($Json)
    try { ConvertTo-JorShape $document.RootElement } finally { $document.Dispose() }
}

function Merge-JorShape {
    <#
    .SYNOPSIS
        One shape for two values that can appear in the same place (the items of an array).
    .PARAMETER Optional
        A field that only one of the two objects has is marked optional ('name?').
    #>
    param($A, $B, [switch]$Optional)

    if ($null -eq $A) { return Copy-JorShape $B }
    if ($null -eq $B) { return Copy-JorShape $A }
    $kindA = Get-JorShapeKind $A
    $kindB = Get-JorShapeKind $B
    if ($kindA -eq 'primitive' -and $kindB -eq 'primitive') { return Join-JorShapeType $A, $B }
    if ($kindA -eq 'primitive') { return Merge-JorShape $B $A -Optional:$Optional }
    if ($kindB -eq 'primitive') {
        $merged = Copy-JorShape $A
        $types = @($B -split '\|' | Where-Object { -not ($_ -eq '[]' -and $kindA -eq 'array') })
        $existing = if ($merged.Contains('@or')) { $merged['@or'] } else { $null }
        $or = Join-JorShapeType (@($existing) + $types)
        if ($or) { $merged['@or'] = $or }
        return $merged
    }
    if ($kindA -ne $kindB) { return 'mixed' }

    $merged = [ordered]@{}
    $or = Join-JorShapeType @($(if ($A.Contains('@or')) { $A['@or'] }), $(if ($B.Contains('@or')) { $B['@or'] }))
    if ($kindA -eq 'array') {
        $merged['[]'] = Merge-JorShape $A['[]'] $B['[]'] -Optional
    }
    else {
        $names = @(@($A.Keys) + @($B.Keys) | Where-Object { $_ -ne '@or' } | ForEach-Object { $_.TrimEnd('?') } | Sort-Object -Unique)
        foreach ($name in $names) {
            $keyA = $A.Keys | Where-Object { $_.TrimEnd('?') -eq $name } | Select-Object -First 1
            $keyB = $B.Keys | Where-Object { $_.TrimEnd('?') -eq $name } | Select-Object -First 1
            $optionalField = ($null -eq $keyA -or $null -eq $keyB -or $keyA.EndsWith('?') -or $keyB.EndsWith('?')) -and $Optional
            $value = Merge-JorShape $(if ($keyA) { $A[$keyA] }) $(if ($keyB) { $B[$keyB] }) -Optional
            $merged[$(if ($optionalField) { "$($name)?" } else { $name })] = $value
        }
    }
    if ($or) { $merged['@or'] = $or }
    $merged
}

function Compare-JorShape {
    <#
    .SYNOPSIS
        The differences between the shape in the contract (Expected) and the shape now (Actual), in Dutch.
    .DESCRIPTION
        Actual may be narrower than Expected (a field that is null in the contract may hold a string
        now is not allowed, the other way round is): a type, field or array item shape that the
        contract does not have, or a required field that is missing, is a difference.
    #>
    param($Expected, $Actual, [string]$Path = '$')

    $kindE = Get-JorShapeKind $Expected
    $kindA = Get-JorShapeKind $Actual
    $allowed = @()
    if ($kindE -eq 'primitive') { $allowed = @($Expected -split '\|') }
    elseif ($Expected.Contains('@or')) { $allowed = @($Expected['@or'] -split '\|') }
    if ($kindE -eq 'array') { $allowed += '[]' }

    if ($kindA -eq 'primitive') {
        foreach ($type in $Actual -split '\|') {
            if ($type -notin $allowed -and -not ($type -eq '[]' -and $allowed -contains '[]')) {
                "${Path}: type '$type' staat niet in het contract ('$(if ($kindE -eq 'primitive') { $Expected } else { $kindE })')"
            }
        }
        return
    }
    if ($Actual.Contains('@or')) {
        foreach ($type in $Actual['@or'] -split '\|') {
            if ($type -notin $allowed) { "${Path}: type '$type' staat niet in het contract" }
        }
    }
    if ($kindE -eq 'primitive') {
        # The contract only saw an empty array: any items are fine.
        if ($kindA -eq 'array' -and $allowed -contains '[]') { return }
        return "${Path}: was '$Expected', is nu $kindA"
    }
    if ($kindE -ne $kindA) {
        return "${Path}: was $kindE, is nu $kindA"
    }
    if ($kindE -eq 'array') {
        return Compare-JorShape $Expected['[]'] $Actual['[]'] "$Path[]"
    }

    $expectedNames = @{}
    foreach ($key in $Expected.Keys) { if ($key -ne '@or') { $expectedNames[$key.TrimEnd('?')] = $key } }
    $actualNames = @{}
    foreach ($key in $Actual.Keys) { if ($key -ne '@or') { $actualNames[$key.TrimEnd('?')] = $key } }
    foreach ($name in @($actualNames.Keys | Sort-Object)) {
        if (-not $expectedNames.ContainsKey($name)) {
            "${Path}.${name}: nieuw veld, staat niet in het contract"
            continue
        }
        if ($actualNames[$name].EndsWith('?') -and -not $expectedNames[$name].EndsWith('?')) {
            "${Path}.${name}: ontbreekt soms, het contract zegt altijd"
        }
        Compare-JorShape $Expected[$expectedNames[$name]] $Actual[$actualNames[$name]] "$Path.$name"
    }
    foreach ($name in @($expectedNames.Keys | Sort-Object)) {
        if (-not $actualNames.ContainsKey($name) -and -not $expectedNames[$name].EndsWith('?')) {
            "${Path}.${name}: veld ontbreekt"
        }
    }
}

function ConvertFrom-JorSseShape {
    <#
    .SYNOPSIS
        Per event name of a Server-Sent Events text: the merged shape of its JSON data.
    #>
    param([string]$Text)

    $events = [ordered]@{}
    foreach ($block in ($Text -replace "`r", '') -split "`n`n") {
        $name = 'message'
        $data = [System.Collections.Generic.List[string]]::new()
        foreach ($line in $block -split "`n") {
            if ($line -match '^event:\s?(.*)$') { $name = $Matches[1] }
            elseif ($line -match '^data:\s?(.*)$') { $data.Add($Matches[1]) }
        }
        if ($data.Count -eq 0) { continue }
        $json = $data -join "`n"
        # Pode closes a stream with an event without data.
        $shape = if ($json.Trim()) { ConvertFrom-JorJsonShape $json } else { 'empty' }
        $events[$name] = Merge-JorShape $(if ($events.Contains($name)) { $events[$name] }) $shape -Optional
    }
    $sorted = [ordered]@{}
    foreach ($key in @($events.Keys | Sort-Object)) { $sorted[$key] = $events[$key] }
    $sorted
}

function ConvertFrom-JorShapeFile {
    <#
    .SYNOPSIS
        Reads a contract file back into ordered dictionaries.
    #>
    param([string]$Path)
    ConvertTo-JorOrderedShape (Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable)
}

function ConvertTo-JorOrderedShape {
    param($Value)
    if ($Value -is [System.Collections.IDictionary]) {
        $ordered = [ordered]@{}
        foreach ($key in @($Value.Keys | Sort-Object)) { $ordered[$key] = ConvertTo-JorOrderedShape $Value[$key] }
        return $ordered
    }
    $Value
}
