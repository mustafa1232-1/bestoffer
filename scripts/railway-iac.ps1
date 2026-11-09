param(
  [ValidateSet('plan', 'apply')]
  [string]$Action = 'plan'
)

$ErrorActionPreference = 'Stop'
$railwayExe = Join-Path $env:APPDATA 'npm\node_modules\@railway\cli\bin\railway.exe'

if (-not (Test-Path -LiteralPath $railwayExe)) {
  throw 'Railway CLI native executable was not found. Install @railway/cli globally first.'
}

# The Railway IaC SDK currently resolves the CLI version through this variable
# on Windows. Point it at the native executable to avoid the npm shim.
$env:_ = $railwayExe

if ($Action -eq 'apply') {
  & $railwayExe config apply --yes
} else {
  & $railwayExe config plan --verbose
}

if ($LASTEXITCODE -ne 0) {
  exit $LASTEXITCODE
}
