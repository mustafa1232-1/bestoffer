param(
  [string]$Service = 'maslaki-web-backup',
  [string]$Environment = 'production'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$source = Join-Path $repoRoot 'build/web_railway_backup'
$backupRoot = Join-Path $repoRoot 'railway-web-backup'
$destination = Join-Path $backupRoot 'public'
$bundleArchive = Join-Path $backupRoot 'web-bundle.tar.gz'

if (-not (Test-Path (Join-Path $source 'main.dart.js'))) {
  throw 'build/web_railway_backup is missing. Build the user web bundle with API_BASE_URL set to the Railway backup origin first.'
}

Push-Location $repoRoot
try {
  node scripts/verifyUserWebBundle.js web_railway_backup
  if ($LASTEXITCODE -ne 0) { throw 'User web bundle verification failed.' }

  if (Test-Path $destination) {
    Remove-Item -LiteralPath $destination -Recurse -Force
  }
  New-Item -ItemType Directory -Path $destination | Out-Null
  Copy-Item -Path "$source\*" -Destination $destination -Recurse -Force

  node scripts/pruneRailwayWebBundle.js $destination
  if ($LASTEXITCODE -ne 0) { throw 'Failed to prune the Railway web bundle.' }

  if (Test-Path $bundleArchive) {
    Remove-Item -LiteralPath $bundleArchive -Force
  }
  tar -czf $bundleArchive -C $destination .
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path $bundleArchive)) {
    throw 'Failed to create the compressed Railway web bundle.'
  }

  # The verified Flutter bundle is generated and intentionally gitignored.
  # --path-as-root isolates the uploaded context to railway-web-backup; the
  # root .railwayignore explicitly permits only that directory for this path.
  railway up $backupRoot --path-as-root --no-gitignore --service $Service --environment $Environment --ci --message 'Deploy verified Maslaki user web backup'
  if ($LASTEXITCODE -ne 0) { throw 'Railway backup deployment failed.' }
} finally {
  Pop-Location
}
