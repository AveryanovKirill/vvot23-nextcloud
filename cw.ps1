param([ValidateSet('check','build','plan','apply','install','verify','destroy')][string]$Action='check')
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$docs = [Environment]::GetFolderPath('MyDocuments')
$bin = Join-Path $docs 'Cloud\cw01\.cw01-tools'
if (Test-Path "$bin\yc.exe") { $env:Path = "$bin;$env:Path" }
if (Test-Path local.tfrc) { $env:TF_CLI_CONFIG_FILE = "$PSScriptRoot\local.tfrc" }
$env:CHECKPOINT_DISABLE = '1'
$key = "$HOME\.ssh\vvot23"
if (!$env:TF_VAR_public_key_path) { $env:TF_VAR_public_key_path = "$docs\Cloud\vvot23\vvot23.pub" }
if ($env:NC_KEY) { $key = $env:NC_KEY }
function Confirm-ExitCode {
    if ($LASTEXITCODE -ne 0) { throw "Command failed ($LASTEXITCODE). See above." }
}
function Invoke-YcRead {
    param([string[]]$Arguments)
    for ($i = 1; $i -le 3; $i++) {
        & yc @Arguments
        if ($LASTEXITCODE -eq 0) { return }
        if ($i -eq 3) { throw "yc $Arguments failed after 3 attempts." }
        Write-Warning "Retrying yc $Arguments ($i/3)"
        Start-Sleep -Seconds (2 * $i)
    }
}
$zoneName = 'ru-itiscl-vvot23'
function New-SecretValue {
    $b = New-Object byte[] 24
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($b) } finally { $rng.Dispose() }
    return [BitConverter]::ToString($b).Replace('-','')
}
$image = 'vvot23-controller'
if ($Action -eq 'build') {
    docker build -t $image .
    Confirm-ExitCode
    docker run --rm --mount "type=bind,source=$PSScriptRoot\ansible,target=/work,readonly" -e ANSIBLE_CONFIG=/work/ansible.cfg $image ansible-playbook -i 'nextcloud,' playbook.yml --syntax-check
    Confirm-ExitCode
    exit 0
}
if ($Action -eq 'check') {
    terraform version
    Confirm-ExitCode
    yc version
    Confirm-ExitCode
    docker version --format '{{.Server.Version}}'
    Confirm-ExitCode
    Write-Host "Private key present: $(Test-Path $key)"
    Write-Host "Public key present: $(Test-Path $env:TF_VAR_public_key_path)"
    yc config get folder-id
    Confirm-ExitCode
    Invoke-YcRead -Arguments @('dns','zone','list')
    Invoke-YcRead -Arguments @('vpc','subnet','list')
    Invoke-YcRead -Arguments @('dns','zone','list-records','--name',$zoneName)
    exit 0
}
if ($Action -in 'plan','apply','destroy') {
    $env:TF_VAR_folder_id = yc config get folder-id
    Confirm-ExitCode
    $env:YC_CLOUD_ID = yc config get cloud-id
    Confirm-ExitCode
    $env:YC_TOKEN = yc iam create-token
    Confirm-ExitCode
    if (!$env:YC_TOKEN -or !$env:TF_VAR_folder_id) { throw 'Check yc profile' }
    if ($Action -eq 'plan') {
        terraform -chdir=terraform init
        Confirm-ExitCode
        terraform -chdir=terraform validate
        Confirm-ExitCode
    }
    terraform -chdir=terraform $Action
    Confirm-ExitCode
    exit 0
}
$ip = terraform -chdir=terraform output -raw vm_public_ip
Confirm-ExitCode
$domain = terraform -chdir=terraform output -raw domain
Confirm-ExitCode
if ($ip -notmatch '^\d+\.\d+\.\d+\.\d+$' -or $domain -ne 'files.vvot23.itiscl.ru') { throw 'Unexpected Terraform outputs' }
Write-Host "vm_public_ip = $ip, domain = $domain"
if ($Action -eq 'verify') {
    Invoke-YcRead -Arguments @('dns','zone','list-records','--name',$zoneName)
    $resolved = docker run --rm $image dig +short $domain A
    Confirm-ExitCode
    Write-Host "dig +short $domain => $resolved"
    if ($resolved -notcontains $ip) { throw 'DNS does not match the VM yet' }
    foreach ($target in @($ip,$domain)) {
        Write-Host "Checking http://$target/"
        $headers = curl.exe -sSI --max-time 15 "http://$target/"
        Confirm-ExitCode
        $headers | Select-String '^(HTTP/|Location:)'
        if ($headers[0] -notmatch '^HTTP/\S+ (200|302)\b' -or ($headers -match '^Location:\s*https://')) {
            throw "Unexpected HTTP response for $target"
        }
        $status = Invoke-RestMethod "http://$target/status.php" -TimeoutSec 15
        $status | Select-Object installed,maintenance,versionstring | Format-List
        if (!$status.installed -or $status.maintenance -or $status.versionstring -ne '30.0.17') { throw 'Check Nextcloud status' }
    }
    exit 0
}
"[nextcloud]","$ip ansible_user=ubuntu nc_domain=$domain" | Set-Content ansible\inventory.ini -Encoding ascii
Get-Content ansible\inventory.ini
$vault = "$env:LOCALAPPDATA\vvot23-cw2"
New-Item -ItemType Directory -Force -Path $vault | Out-Null
foreach ($name in @('NC_DB_PASSWORD','NC_ADMIN_PASSWORD')) {
    $path = "$vault\$name.xml"
    if (!(Test-Path $path)) {
        New-SecretValue | ConvertTo-SecureString -AsPlainText -Force | Export-Clixml $path
    }
    $secret = Import-Clixml $path
    $value = [Net.NetworkCredential]::new('', $secret).Password
    [Environment]::SetEnvironmentVariable($name, $value, 'Process')
}
docker run --rm --mount "type=bind,source=$PSScriptRoot\ansible,target=/work,readonly" --mount "type=bind,source=$key,target=/run/key,readonly" --mount "type=bind,source=$vault,target=/vault" -e ANSIBLE_CONFIG=/work/ansible.cfg -e NC_DB_PASSWORD -e NC_ADMIN_PASSWORD $image sh -ec 'install -m 600 /run/key /tmp/key && ansible-playbook -i inventory.ini playbook.yml --private-key /tmp/key'
Confirm-ExitCode

