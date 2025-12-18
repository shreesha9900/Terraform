# Check if AWS CLI is installed silently
if (-not (Get-Command "aws" -ErrorAction SilentlyContinue)) {
    $installerPath = "$env:TEMP\AWSCLIV2.msi"
    Invoke-WebRequest -Uri "https://awscli.amazonaws.com/AWSCLIV2.msi" -OutFile $installerPath -UseBasicParsing | Out-Null
    Start-Process msiexec.exe -ArgumentList "/i `"$installerPath`" /quiet" -Wait
    Remove-Item $installerPath
    # No output here
}

# Retrieve VPCs and map by Name tag
$vpcs = aws ec2 describe-vpcs --query "Vpcs[].{VpcId:VpcId,Tags:Tags}" 2>$null | ConvertFrom-Json
$vpc_map = @{}
foreach ($vpc in $vpcs) {
    foreach ($tag in $vpc.Tags) {
        if ($tag.Key -eq "Name") {
            $vpc_map[$tag.Value] = $vpc.VpcId
        }
    }
}

# Retrieve Subnets and map by Name tag
$subnets = aws ec2 describe-subnets --query "Subnets[].{SubnetId:SubnetId,Tags:Tags}" 2>$null | ConvertFrom-Json
$subnet_map = @{}
foreach ($subnet in $subnets) {
    if ($subnet.Tags -ne $null) {
        foreach ($tag in $subnet.Tags) {
            if ($tag.Key -eq "Name") {
                $subnet_map[$tag.Value] = $subnet.SubnetId
            }
        }
    }
}

# Prepare output: serialize maps as JSON strings (all values strings)
$output = @{
    vpcs    = ($vpc_map | ConvertTo-Json -Compress)
    subnets = ($subnet_map | ConvertTo-Json -Compress)
}

# Output exactly one JSON string
$output | ConvertTo-Json -Compress
