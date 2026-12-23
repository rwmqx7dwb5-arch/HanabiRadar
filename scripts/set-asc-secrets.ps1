# Registers the App Store Connect API key as GitHub Actions secrets. Run it yourself:
#   .\scripts\set-asc-secrets.ps1 -KeyFile <path to AuthKey_XXXX.p8> -IssuerId <Issuer ID>
param(
    [Parameter(Mandatory)] [string] $KeyFile,
    [Parameter(Mandatory)] [string] $IssuerId
)
$ErrorActionPreference = 'Stop'
$repo = 'rwmqx7dwb5-arch/HanabiRadar'
$file = Get-Item -LiteralPath $KeyFile
if ($file.BaseName -notmatch '^AuthKey_(\w+)$') { throw 'Expected a file named AuthKey_<KeyID>.p8' }
$keyId = $Matches[1]
$content = [Convert]::ToBase64String([IO.File]::ReadAllBytes($file.FullName))

gh secret set ASC_KEY_ID -R $repo --body $keyId
if ($LASTEXITCODE) { throw 'gh secret set failed' }
gh secret set ASC_ISSUER_ID -R $repo --body $IssuerId
if ($LASTEXITCODE) { throw 'gh secret set failed' }
$content | gh secret set ASC_KEY_CONTENT -R $repo
if ($LASTEXITCODE) { throw 'gh secret set failed' }
Write-Host 'Done. Three secrets registered.'
