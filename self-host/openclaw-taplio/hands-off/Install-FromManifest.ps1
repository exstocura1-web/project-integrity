#Requires -Version 5.1
<#
  Hands-off deploy: sync OpenClaw Taplio stack from this PC to VPS and run remote finalization.
  Usage (from repo):
    powershell -ExecutionPolicy Bypass -File .\hands-off\Install-FromManifest.ps1
  Optional:
    powershell -ExecutionPolicy Bypass -File .\hands-off\Install-FromManifest.ps1 -ManifestPath C:\path\to\manifest.json
#>
param(
  [string]$ManifestPath = (Join-Path $PSScriptRoot "manifest.json")
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Write-Step($msg) { Write-Host "`n==> $msg" -ForegroundColor Cyan }
function Write-Ok($msg) { Write-Host "[OK] $msg" -ForegroundColor Green }
function Write-Fail($msg) { Write-Host "[FAIL] $msg" -ForegroundColor Red }

function Get-JsonObject([string]$path) {
  if (-not (Test-Path -LiteralPath $path)) { throw "Manifest not found: $path" }
  $raw = Get-Content -LiteralPath $path -Raw -Encoding UTF8
  return ($raw | ConvertFrom-Json)
}

function Assert-Cmd($name) {
  $c = Get-Command $name -ErrorAction SilentlyContinue
  if (-not $c) { throw "Missing '$name' in PATH. Install OpenSSH Client (Windows Optional Feature) or add it to PATH." }
}

function Invoke-Scp {
  param([string[]]$Arguments)
  $exe = Get-Command scp -ErrorAction Stop
  & $exe.Source @Arguments
  Test-LastExitCode "scp failed"
}

function Invoke-Ssh {
  param([string[]]$Arguments)
  $exe = Get-Command ssh -ErrorAction Stop
  & $exe.Source @Arguments
  Test-LastExitCode "ssh failed"
}

function Test-LastExitCode([string]$ctx) {
  if ($LASTEXITCODE -ne 0) { throw "$ctx (exit $LASTEXITCODE)" }
}

function Get-Bool([object]$value, [bool]$default) {
  if ($null -eq $value) { return $default }
  return [bool]$value
}

try {
  Write-Step "Loading manifest"
  $m = Get-JsonObject $ManifestPath

  $hostName = [string]$m.vps.host
  $sshUser = [string]$m.vps.user
  $sshPort = 22
  if ($null -ne $m.vps.sshPort) { $sshPort = [int]$m.vps.sshPort }
  if ([string]::IsNullOrWhiteSpace($hostName)) { throw "manifest.vps.host is required" }
  if ([string]::IsNullOrWhiteSpace($sshUser)) { throw "manifest.vps.user is required" }

  $remotePath = [string]$m.vps.remoteStackPath
  if ([string]::IsNullOrWhiteSpace($remotePath)) { throw "manifest.vps.remoteStackPath is required" }

  $repoRoot = [string]$m.local.repoRoot
  $rel = [string]$m.local.stackRelativePath
  if ([string]::IsNullOrWhiteSpace($repoRoot) -or [string]::IsNullOrWhiteSpace($rel)) {
    throw "manifest.local.repoRoot and manifest.local.stackRelativePath are required"
  }

  $localStack = Join-Path $repoRoot $rel
  if (-not (Test-Path -LiteralPath $localStack)) {
    throw "Local stack folder not found: $localStack"
  }

  Assert-Cmd "scp"
  Assert-Cmd "ssh"

  $sshCommon = @("-p", "$sshPort")
  $keyPath = ""
  if ($null -ne $m.vps.privateKeyPath) { $keyPath = [string]$m.vps.privateKeyPath }
  if (-not [string]::IsNullOrWhiteSpace($keyPath)) {
    if (-not (Test-Path -LiteralPath $keyPath)) { throw "VPS private key not found: $keyPath" }
    $resolvedKey = (Resolve-Path -LiteralPath $keyPath).Path
    $sshCommon += @("-i", $resolvedKey)
  }
  $strict = $true
  if ($null -ne $m.vps.strictHostKeyChecking) { $strict = [bool]$m.vps.strictHostKeyChecking }
  if (-not $strict) {
    $sshCommon += @("-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=NUL")
  }
  $knownHostsPath = ""
  if ($null -ne $m.vps.knownHostsPath) { $knownHostsPath = [string]$m.vps.knownHostsPath }
  if (-not [string]::IsNullOrWhiteSpace($knownHostsPath)) {
    $sshCommon += @("-o", "UserKnownHostsFile=$knownHostsPath")
  }

  Write-Step "Ensuring remote directory exists"
  $mkdirRemote = "mkdir -p '$remotePath' && chmod 700 '$remotePath' || true"
  Invoke-Ssh ($sshCommon + @("${sshUser}@${hostName}", $mkdirRemote))

  Write-Step "Uploading stack folder (scp -r)"
  $scpPortArgs = @("-P", "$sshPort")
  if (-not [string]::IsNullOrWhiteSpace($keyPath)) {
    $resolvedKey = (Resolve-Path -LiteralPath $keyPath).Path
    $scpPortArgs += @("-i", $resolvedKey)
  }
  if (-not $strict) {
    $scpPortArgs += @("-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=NUL")
  }
  if (-not [string]::IsNullOrWhiteSpace($knownHostsPath)) {
    $scpPortArgs += @("-o", "UserKnownHostsFile=$knownHostsPath")
  }

  $scpTarget = "${sshUser}@${hostName}:${remotePath}/"
  Invoke-Scp ($scpPortArgs + @("-r", (Join-Path $localStack "*"), $scpTarget))

  if (-not $m.agentConfig) { throw "manifest.agentConfig is required" }
  $agentSource = [string]$m.agentConfig.source
  $agentPath = ""
  if ($null -ne $m.agentConfig.path) { $agentPath = [string]$m.agentConfig.path }

  if ($agentSource -eq "example") {
    Write-Step "Remote: seed openclaw-agent.json from example template"
    $remoteSeed = @"
set -euo pipefail
cd '$remotePath'
cp -f openclaw-agent.example.json openclaw-agent.json
chmod 600 openclaw-agent.json || true
"@
    Invoke-Ssh ($sshCommon + @("${sshUser}@${hostName}", $remoteSeed))
  }
  elseif ($agentSource -eq "local") {
    if ([string]::IsNullOrWhiteSpace($agentPath)) { throw "agentConfig.path is required when agentConfig.source=local" }
    if (-not (Test-Path -LiteralPath $agentPath)) { throw "agentConfig.path not found: $agentPath" }
    Write-Step "Uploading openclaw-agent.json from local path"
    Invoke-Scp ($scpPortArgs + @((Resolve-Path -LiteralPath $agentPath).Path, "${sshUser}@${hostName}:${remotePath}/openclaw-agent.json"))
  }
  else {
    throw "agentConfig.source must be 'example' or 'local'"
  }

  if (-not $m.remoteSteps) { throw "manifest.remoteSteps is required" }
  $installJq = Get-Bool $m.remoteSteps.installJq $true
  $renderEnv = Get-Bool $m.remoteSteps.renderEnv $true
  $allowPh = Get-Bool $m.remoteSteps.allowPlaceholdersInJson $true
  $dedupeProxy = Get-Bool $m.remoteSteps.dedupeSystemdProxy $true
  $removeOrphans = Get-Bool $m.remoteSteps.composeRemoveOrphans $true
  $restart = Get-Bool $m.remoteSteps.restartService $true
  $showStatus = Get-Bool $m.remoteSteps.showStatus $true
  $opsProfile = $false
  if ($null -ne $m.remoteSteps.opsProfile) { $opsProfile = [bool]$m.remoteSteps.opsProfile }

  $phFlag = if ($allowPh) { "ALLOW_PLACEHOLDERS=1 " } else { "" }
  $composeExtra = if ($opsProfile) { " --profile ops" } else { "" }

  $installJqBash = if ($installJq) { "true" } else { "false" }
  $renderEnvBash = if ($renderEnv) { "true" } else { "false" }
  $dedupeProxyBash = if ($dedupeProxy) { "true" } else { "false" }
  $restartBash = if ($restart) { "true" } else { "false" }
  $removeOrphansBash = if ($removeOrphans) { "true" } else { "false" }
  $showStatusBash = if ($showStatus) { "true" } else { "false" }

  $remoteMain = @"
set -euo pipefail
cd '$remotePath'
chmod +x render-env-from-json.sh hostinger-vps-bootstrap.sh install-systemd.sh update-stack.sh post-bootstrap-check.sh || true
if [ "$installJqBash" = "true" ]; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y
  apt-get install -y jq
fi
if [ "$renderEnvBash" = "true" ]; then
  ${phFlag}./render-env-from-json.sh '$remotePath/openclaw-agent.json' '$remotePath/.env'
fi
if [ "$dedupeProxyBash" = "true" ]; then
  if [ -f /etc/systemd/system/openclaw-taplio.service ]; then
    sed -i 's/ -f docker-compose.proxy.yml//g' /etc/systemd/system/openclaw-taplio.service || true
    systemctl daemon-reload
  fi
fi
install -m 0644 '$remotePath/openclaw-taplio.service' /etc/systemd/system/openclaw-taplio.service
systemctl daemon-reload
systemctl enable openclaw-taplio
if [ "$restartBash" = "true" ]; then
  systemctl restart openclaw-taplio
fi
if [ "$removeOrphansBash" = "true" ]; then
  docker compose -f '$remotePath/docker-compose.yml'$composeExtra up -d --remove-orphans
fi
if [ "$showStatusBash" = "true" ]; then
  systemctl status openclaw-taplio --no-pager || true
  docker compose -f '$remotePath/docker-compose.yml'$composeExtra ps || true
fi
"@

  Write-Step "Remote finalize (jq, render .env, systemd, compose)"
  Invoke-Ssh ($sshCommon + @("${sshUser}@${hostName}", $remoteMain))

  Write-Ok "Hands-off deploy completed."
  Write-Host ""
  Write-Host "Next: edit secrets on VPS if you used agentConfig.source=example:" -ForegroundColor Yellow
  Write-Host "  ssh ${sshUser}@${hostName} -p $sshPort" -ForegroundColor Gray
  Write-Host "  nano ${remotePath}/openclaw-agent.json" -ForegroundColor Gray
  Write-Host "  cd ${remotePath} && sudo ./render-env-from-json.sh && sudo systemctl restart openclaw-taplio" -ForegroundColor Gray
}
catch {
  Write-Fail $_.Exception.Message
  exit 1
}
