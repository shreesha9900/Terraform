# vmwarePS.ps1 - MULTIPLE VMs (one per CSV row)
$csvPath = Join-Path $PSScriptRoot "vmwareCSV.csv"

if (-not (Test-Path $csvPath)) {
    Write-Error "CSV file not found: $csvPath"
    exit 1
}

# Read ALL rows from CSV
$data = Import-Csv -Path $csvPath

# Convert numeric columns for each row
foreach ($row in $data) {
    $row.cpu        = [int]$row.cpu
    $row.memory_mb  = [int]$row.memory_mb
    $row.disk1_gb   = [int]$row.disk1_gb
    $row.disk2_gb   = [int]$row.disk2_gb
}

# EXTERNAL DATA SOURCE FORMAT:
# Return a map<string,string>.
# "servers" must be a JSON STRING representing a JSON ARRAY of objects.
@{
    servers = ($data | ConvertTo-Json -Depth 5)
} | ConvertTo-Json -Compress | Write-Output
