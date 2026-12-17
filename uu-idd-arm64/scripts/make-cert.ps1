$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$certDir = Join-Path $root "cert"
New-Item -ItemType Directory -Force -Path $certDir | Out-Null

$subject = "CN=GameViewer Virtual Display ARM64 Local Build"
$existing = Get-ChildItem -Path "Cert:\LocalMachine\My" | Where-Object { $_.Subject -eq $subject }
foreach ($c in $existing) { Remove-Item -Path $c.PSPath -Force }

$cert = New-SelfSignedCertificate `
    -Type CodeSigningCert `
    -Subject $subject `
    -FriendlyName "GameViewer VDD ARM64 Local" `
    -CertStoreLocation "Cert:\LocalMachine\My" `
    -NotAfter (Get-Date).AddYears(5) `
    -KeyExportPolicy Exportable `
    -HashAlgorithm SHA256 `
    -KeyUsage DigitalSignature

$pfxPath = Join-Path $certDir "GameViewerVDD.pfx"
$cerPath = Join-Path $certDir "GameViewerVDD.cer"
$pwd = ConvertTo-SecureString -String "GameViewerVDD!" -Force -AsPlainText
Export-PfxCertificate -Cert $cert -FilePath $pfxPath -Password $pwd | Out-Null
Export-Certificate -Cert $cert -FilePath $cerPath | Out-Null

Write-Output ("THUMBPRINT=" + $cert.Thumbprint)
Write-Output ("PFX=" + $pfxPath)
Write-Output ("CER=" + $cerPath)
