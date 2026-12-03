# Reproduce the synthetic completion workload. Start llama-server separately.
param(
    [ValidateSet(100,400,800,1500)][int]$Lines = 1500,
    [ValidateRange(1,100)][int]$Runs = 1,
    [string]$Server = "http://127.0.0.1:8080"
)
$ErrorActionPreference = 'Stop'
$prompt = (1..$Lines | ForEach-Object {
    "Node $_ represents a weighted graph vertex with edges, costs, heuristic values and search constraints."
}) -join "`n"
$body = @{
    prompt = $prompt
    n_predict = 512
    temperature = 1.0
    top_k = 20
    top_p = 0.95
    min_p = 0.0
    seed = 42
    cache_prompt = $false
    ignore_eos = $true
    stream = $false
} | ConvertTo-Json
1..$Runs | ForEach-Object {
    Write-Host "RUN $_"
    $r = Invoke-RestMethod -Uri "$($Server.TrimEnd('/'))/completion" -Method Post -ContentType "application/json" -Body $body
    $r.timings | Format-List
    if ($r.timings.cache_n -ne 0 -or $r.timings.predicted_n -ne 512) {
        Write-Warning "Unexpected cache reuse or output length; do not compare directly."
    }
}
