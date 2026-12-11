function Get-JorMemberValue {
    <#
    .SYNOPSIS
        Reads a key from a dictionary or a property from an object, case-insensitively.
        Returns $null when it does not exist (safe under StrictMode).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        $InputObject,

        [Parameter(Mandatory)]
        [string]
        $Name
    )

    if ($null -eq $InputObject) {
        return $null
    }
    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($key in $InputObject.Keys) {
            if ([string]::Equals([string]$key, $Name, [System.StringComparison]::OrdinalIgnoreCase)) {
                return $InputObject[$key]
            }
        }
        return $null
    }
    $property = $InputObject.PSObject.Properties[$Name]
    if ($property) {
        return $property.Value
    }
    return $null
}

function ConvertTo-JorBool {
    <#
    .SYNOPSIS
        Converts JSON/UI input to a boolean without the [bool]'false' -eq $true trap.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        $Value
    )

    if ($null -eq $Value) { return $false }
    if ($Value -is [bool]) { return $Value }
    if ($Value -is [string]) { return $Value.Trim() -in @('true', '1', 'yes', 'ja', 'on') }
    if ($Value -is [System.Management.Automation.SwitchParameter]) { return $Value.IsPresent }
    return [bool]$Value
}

function ConvertTo-JorTrimmedString {
    <#
    .SYNOPSIS
        Returns a trimmed string, or $null for null/whitespace.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        $Value
    )

    if ($null -eq $Value) { return $null }
    $text = ([string]$Value).Trim()
    if ($text.Length -eq 0) { return $null }
    return $text
}
