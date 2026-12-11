function Merge-JorHashtable {
    <#
    .SYNOPSIS
        Recursively merges Override into Base and returns a new hashtable.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Base,

        [Parameter(Mandatory)]
        [AllowNull()]
        [System.Collections.IDictionary]
        $Override
    )

    $result = @{}
    foreach ($key in $Base.Keys) {
        $result[$key] = $Base[$key]
    }
    if ($null -eq $Override) {
        return $result
    }

    foreach ($key in $Override.Keys) {
        $baseValue = if ($result.ContainsKey($key)) { $result[$key] } else { $null }
        $overrideValue = $Override[$key]
        if ($baseValue -is [System.Collections.IDictionary] -and $overrideValue -is [System.Collections.IDictionary]) {
            $result[$key] = Merge-JorHashtable -Base $baseValue -Override $overrideValue
        }
        else {
            $result[$key] = $overrideValue
        }
    }
    return $result
}
