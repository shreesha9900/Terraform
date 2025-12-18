Param (
    [string]$csvFile = "servers.csv"
)

$vms = @{}
Import-Csv -Path $csvFile | ForEach-Object {
    $key = $_.key
    $_.virtual_network_address = @($_.virtual_network_address)
    $_.subnet_address_prefixes = @($_.subnet_address_prefixes)
    $obj = $_ | Select-Object -ExcludeProperty key
    $vms[$key] = $obj
}

# Flatten for Terraform external provider
$output = @{
    vms = ($vms | ConvertTo-Json -Compress -Depth 10)
}

$output | ConvertTo-Json -Compress


