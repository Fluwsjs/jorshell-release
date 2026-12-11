function ConvertTo-JorRedactedValue {
    <#
    .SYNOPSIS
        Returns a copy of the input that is safe to log: secrets are replaced by '***'.
    .DESCRIPTION
        Dictionary keys whose name looks like a secret (password, secret, token, credential, ...)
        are masked, as are SecureString and PSCredential values anywhere in the structure.
        Unknown object types are converted to their string representation.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyString()]
        [AllowEmptyCollection()]
        $InputObject,

        [int]
        $Depth = 0
    )

    $mask = '***'
    $sensitiveKey = '(?i)(passw|pwd|secret|token|apikey|api_key|credential|privatekey|private_key|connectionstring)'

    if ($null -eq $InputObject) {
        return $null
    }
    if ($Depth -gt 8) {
        return '[te diep genest]'
    }
    if ($InputObject -is [securestring] -or $InputObject -is [pscredential]) {
        return $mask
    }
    if ($InputObject -is [string] -or $InputObject -is [bool] -or $InputObject -is [datetime] -or
        $InputObject -is [datetimeoffset] -or $InputObject -is [guid] -or $InputObject -is [enum] -or
        $InputObject -is [decimal] -or $InputObject.GetType().IsPrimitive) {
        return $InputObject
    }
    if ($InputObject -is [System.Collections.IDictionary]) {
        $copy = [ordered]@{}
        foreach ($key in $InputObject.Keys) {
            $name = [string]$key
            $copy[$name] = if ($name -match $sensitiveKey) {
                $mask
            }
            else {
                ConvertTo-JorRedactedValue -InputObject $InputObject[$key] -Depth ($Depth + 1)
            }
        }
        return $copy
    }
    if ($InputObject -is [System.Management.Automation.PSCustomObject]) {
        $copy = [ordered]@{}
        foreach ($property in $InputObject.PSObject.Properties) {
            $copy[$property.Name] = if ($property.Name -match $sensitiveKey) {
                $mask
            }
            else {
                ConvertTo-JorRedactedValue -InputObject $property.Value -Depth ($Depth + 1)
            }
        }
        return [pscustomobject]$copy
    }
    if ($InputObject -is [System.Collections.IEnumerable]) {
        $items = [System.Collections.Generic.List[object]]::new()
        foreach ($item in $InputObject) {
            $items.Add((ConvertTo-JorRedactedValue -InputObject $item -Depth ($Depth + 1)))
        }
        return , $items.ToArray()
    }
    return [string]$InputObject
}
