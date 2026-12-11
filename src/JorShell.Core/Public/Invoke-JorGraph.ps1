function Invoke-JorGraph {
    <#
    .SYNOPSIS
        Calls Microsoft Graph for the tenant in the context, with paging, throttling retries and
        a tenant check on every request.
    .DESCRIPTION
        Wrapper around Invoke-MgGraphRequest (Microsoft.Graph.Authentication only):
        - verifies before every request that the Graph session belongs to the context's tenant;
        - follows @odata.nextLink with -All;
        - retries 429/503/504 using Retry-After (or exponential backoff);
        - refuses writes from a Reader context (PATCH/PUT/DELETE always, POST unless -ReadOnlyPost),
          so a read action cannot change anything even when signed in interactively;
        - refuses every write during a WhatIf preview, and in a run of an action that changes,
          every write outside the script block of Invoke-JorChange;
        - only talks to https://graph.microsoft.com.
        Collection responses are unwrapped: every item of 'value' is written to the pipeline.
    .PARAMETER JorContext
        The context returned by Connect-JorTenant.
    .PARAMETER Uri
        Relative path ('users', 'beta/users') or full graph.microsoft.com URL, query included.
    .PARAMETER Method
        HTTP method. Default GET.
    .PARAMETER Body
        Request body: object (sent as JSON) or JSON string.
    .PARAMETER ApiVersion
        v1.0 (default) or beta, used for relative paths without a version.
    .PARAMETER All
        Follow @odata.nextLink until all pages are read.
    .PARAMETER ConsistencyLevelEventual
        Adds ConsistencyLevel: eventual (needed for $count, $search and advanced filters).
    .PARAMETER Headers
        Extra request headers.
    .PARAMETER ReadOnlyPost
        Declares that this POST only reads (for example getByIds or a report query), so it is
        allowed from a Reader context.
    .PARAMETER MaxRetries
        Maximum retries for throttling and temporary errors. Default 5.
    .PARAMETER Raw
        Return every page body as is, without unwrapping 'value'.
    .EXAMPLE
        Invoke-JorGraph -JorContext $ctx -Uri 'users?$select=id,displayName' -All
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('JorShell.Context')]
        $JorContext,

        [Parameter(Mandatory, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Uri,

        [ValidateSet('GET', 'POST', 'PATCH', 'PUT', 'DELETE')]
        [string]
        $Method = 'GET',

        $Body,

        [ValidateSet('v1.0', 'beta')]
        [string]
        $ApiVersion = 'v1.0',

        [switch]
        $All,

        [switch]
        $ConsistencyLevelEventual,

        [System.Collections.IDictionary]
        $Headers,

        [switch]
        $ReadOnlyPost,

        [ValidateRange(0, 10)]
        [int]
        $MaxRetries = 5,

        [switch]
        $Raw
    )

    if ($Method -in 'PATCH', 'PUT', 'DELETE' -or ($Method -eq 'POST' -and -not $ReadOnlyPost)) {
        if (Get-JorMemberValue -InputObject $JorContext -Name 'WhatIf') {
            throw "Geweigerd: tijdens een WhatIf-preview wijzigt JorShell niets ($Method). Zet elke wijziging in Invoke-JorChange; die plant haar in de preview."
        }
        if ($JorContext.Role -eq 'Reader') {
            throw "Geweigerd: een leesactie (Reader) mag geen $Method uitvoeren. Gebruik een wijzigactie met de Operator-rol."
        }
        if ((Get-JorMemberValue -InputObject $JorContext -Name 'ChangeGuard') -and -not ([int](Get-JorMemberValue -InputObject $JorContext -Name 'ActiveChange') -gt 0)) {
            throw "Geweigerd: een wijziging via Graph ($Method) moet in Invoke-JorChange staan, zodat ze in de preview en het auditlog komt."
        }
    }

    $requestHeaders = @{}
    if ($Headers) {
        foreach ($key in $Headers.Keys) { $requestHeaders[$key] = $Headers[$key] }
    }
    if ($ConsistencyLevelEventual) {
        $requestHeaders['ConsistencyLevel'] = 'eventual'
    }

    $next = Resolve-JorGraphUri -Uri $Uri -ApiVersion $ApiVersion
    $page = 0
    while ($next) {
        $page++
        $attempt = 0
        while ($true) {
            Assert-JorGraphTenant -JorContext $JorContext
            $response = Invoke-JorGraphRequestRaw -Method $Method -Uri $next -Body $Body -Headers $requestHeaders
            if ($response.StatusCode -in 429, 503, 504 -and $attempt -lt $MaxRetries) {
                $attempt++
                $delay = Get-JorRetryDelay -Headers $response.Headers -Attempt $attempt
                Write-JorLog -Level Warn -Message "Graph is tijdelijk niet beschikbaar of druk ($($response.StatusCode)). Poging $attempt van $MaxRetries over $delay s."
                Start-Sleep -Seconds $delay
                continue
            }
            break
        }
        if ($response.StatusCode -ge 400) {
            throw (Format-JorGraphError -StatusCode $response.StatusCode -Body $response.Body -Uri $next)
        }

        $body = $response.Body
        if ($Raw) {
            $body
        }
        elseif ($null -ne $body -and $body.PSObject.Properties['value'] -and $body.value -is [System.Collections.IEnumerable] -and $body.value -isnot [string]) {
            foreach ($item in $body.value) { $item }
        }
        elseif ($null -ne $body) {
            $body
        }

        $next = $null
        if ($All -and $null -ne $body) {
            $next = [string](Get-JorMemberValue -InputObject $body -Name '@odata.nextLink')
            if ($next) {
                $next = Resolve-JorGraphUri -Uri $next
                if ($page % 10 -eq 0) {
                    Write-JorLog -Message "Graph: $page pagina's gelezen..."
                }
            }
        }
    }
}
