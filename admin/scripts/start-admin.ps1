param(
  [uri]$ApiBaseUrl = 'http://localhost:3000/api/v1',
  [switch]$Build
)
$ErrorActionPreference = 'Stop'
if ($ApiBaseUrl.Scheme -notin @('http', 'https') -or $ApiBaseUrl.AbsolutePath.TrimEnd('/') -ne '/api/v1') {
  throw 'API_BASE_URL doit être une URL HTTP(S) absolue se terminant par /api/v1.'
}
if ($ApiBaseUrl.Scheme -ne 'https' -and $ApiBaseUrl.Host -notin @('localhost', '127.0.0.1')) {
  throw 'HTTPS est requis pour une API distante.'
}
Push-Location (Split-Path $PSScriptRoot -Parent)
try {
  $define = 'API_BASE_URL=' + $ApiBaseUrl.AbsoluteUri.TrimEnd('/')
  if ($Build) { flutter build web --no-wasm-dry-run --dart-define $define }
  else { flutter run -d chrome --web-port=3001 --dart-define $define }
  if ($LASTEXITCODE -ne 0) { throw 'La commande Flutter a échoué.' }
} finally { Pop-Location }
