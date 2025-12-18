Param (
  [string]$csvFile = "servers.csv"
)

$vms = @{}

Import-Csv -Path $csvFile | ForEach-Object {
    $key = $_.key
    $obj = $_ | Select-Object -ExcludeProperty key
    $vms[$key] = $obj
}

$output = @{ vms = ($vms | ConvertTo-Json -Compress -Depth 10) }

$output | ConvertTo-Json -Compress
