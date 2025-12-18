Param (
  [string]$key_name,
  [string]$region
)

try {
  aws ec2 describe-key-pairs --region $region --key-names $key_name --output json | Out-Null
  $exists = "true"
} catch {
  $exists = "false"
}

$output = @{ exists = $exists }
$output | ConvertTo-Json -Compress
