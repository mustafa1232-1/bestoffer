param(
  [string]$Service = 'maslaki-web-backup',
  [string]$Environment = 'production'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$source = Join-Path $repoRoot 'build/web_main'
$backupRoot = Join-Path $repoRoot 'railway-web-backup'
$destination = Join-Path $backupRoot 'public'

if (-not (Test-Path (Join-Path $source 'main.dart.js'))) {
  throw 'build/web_main is missing. Build and verify the user web bundle first.'
}

Push-Location $repoRoot
try {
  node scripts/verifyUserWebBundle.js
  if ($LASTEXITCODE -ne 0) { throw 'User web bundle verification failed.' }

  if (Test-Path $destination) {
    Remove-Item -LiteralPath $destination -Recurse -Force
  }
  New-Item -ItemType Directory -Path $destination | Out-Null
  Copy-Item -Path "$source\*" -Destination $destination -Recurse -Force

  # The verified Flutter bundle is generated and intentionally gitignored.
  # --path-as-root isolates the uploaded context to railway-web-backup; the
  # root .railwayignore explicitly permits only that directory for this path.
  railway up $backupRoot --path-as-root --no-gitignore --service $Service --environment $Environment --ci --message 'Deploy verified Maslaki user web backup'
  if ($LASTEXITCODE -ne 0) { throw 'Railway backup deployment failed.' }
} finally {
  Pop-Location
}
