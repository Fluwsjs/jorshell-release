function Invoke-JorGraphBatch {
    <#
    .SYNOPSIS
        Sends many Graph GET requests in JSON batches of 20 and returns one response per request.
    .DESCRIPTION
        For lookups per object, such as the member count of every group, without one HTTP call
        per object. Only GET requests are accepted, so a batch is allowed from a read action
        (Reader context). Requests that are throttled (429) are retried after Retry-After.
    .PARAMETER JorContext
        The context returned by Connect-JorTenant.
    .PARAMETER Request
        Requests as { id, url } with a relative url such as 'groups/<id>/members/$count'. Ids must be unique.
    .PARAMETER Headers
        Headers for every request, for example @{ ConsistencyLevel = 'eventual' }.
    .PARAMETER ApiVersion
        v1.0 (default) or beta.
    .OUTPUTS
        PSCustomObject with Id, Status and Body per request.
    .EXAMPLE
        Invoke-JorGraphBatch -JorContext $ctx -Request @(@{ id = '1'; url = 'groups/<id>/members/$count' }) -Headers @{ ConsistencyLevel = 'eventual' }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Request,

        [System.Collections.IDictionary]
        $Headers,

        [ValidateSet('v1.0', 'beta')]
        [string]
        $ApiVersion = 'v1.0'
    )

    $pending = [System.Collections.Generic.List[object]]::new()
    foreach ($item in $Request) {
        $id = [string](Get-JorMemberValue -InputObject $item -Name 'id')
        $url = [string](Get-JorMemberValue -InputObject $item -Name 'url')
        $method = [string](Get-JorMemberValue -InputObject $item -Name 'method')
        if (-not $id -or -not $url -or $url -match '^[a-z]+://' -or ($method -and $method -ne 'GET')) {
            throw 'Invoke-JorGraphBatch accepteert alleen GET-verzoeken met een id en een relatieve url.'
        }
        $entry = [ordered]@{ id = $id; method = 'GET'; url = '/' + $url.TrimStart('/') }
        if ($Headers -and $Headers.Count -gt 0) {
            $entry.headers = @{}
            foreach ($key in $Headers.Keys) { $entry.headers[[string]$key] = [string]$Headers[$key] }
        }
        $pending.Add($entry)
    }

    $attempt = 0
    while ($pending.Count -gt 0) {
        $retry = [System.Collections.Generic.List[object]]::new()
        $wait = 0
        for ($offset = 0; $offset -lt $pending.Count; $offset += 20) {
            $chunk = @($pending.GetRange($offset, [Math]::Min(20, $pending.Count - $offset)))
            $response = Invoke-JorGraph -JorContext $JorContext -Uri "$ApiVersion/`$batch" -Method POST -ReadOnlyPost -Body @{ requests = $chunk }
            foreach ($answer in @($response.responses)) {
                $status = [int]$answer.status
                if ($status -eq 429 -and $attempt -lt 5) {
                    $retry.Add(($chunk | Where-Object { $_.id -eq [string]$answer.id } | Select-Object -First 1))
                    $after = [string](Get-JorMemberValue -InputObject (Get-JorMemberValue -InputObject $answer -Name 'headers') -Name 'Retry-After')
                    $seconds = 0
                    if ([int]::TryParse($after, [ref]$seconds)) { $wait = [Math]::Max($wait, [Math]::Min($seconds, 60)) }
                    continue
                }
                [pscustomobject]@{ Id = [string]$answer.id; Status = $status; Body = Get-JorMemberValue -InputObject $answer -Name 'body' }
            }
        }
        $pending = $retry
        if ($pending.Count -gt 0) {
            $attempt++
            $delay = [Math]::Max($wait, [int][Math]::Pow(2, $attempt))
            Write-JorLog -Level Warn -Message "Graph beperkt het aantal verzoeken. $($pending.Count) verzoek(en) opnieuw over $delay s."
            Start-Sleep -Seconds $delay
        }
    }
}
