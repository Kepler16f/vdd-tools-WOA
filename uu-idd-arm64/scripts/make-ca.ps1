$ErrorActionPreference = "Stop"
$out = "C:\dev\vd\uu-idd-arm64\cert\ca"
New-Item -ItemType Directory -Force -Path $out | Out-Null

$root = New-SelfSignedCertificate -Type Custom -Subject "CN=GameViewer Virtual Display Local Root CA" `
  -KeyUsage CertSign,CRLSign,DigitalSignature -KeyUsageProperty Sign -TextExtension @("2.5.29.19={critical}{text}ca=true&pathlength=1") `
  -KeyExportPolicy Exportable -HashAlgorithm SHA256 -CertStoreLocation "Cert:\LocalMachine\My" `
  -NotAfter (Get-Date).AddYears(10)
$leaf = New-SelfSignedCertificate -Type CodeSigningCert -Subject "CN=GameViewer Virtual Display ARM64 Local Publisher" `
  -Signer $root -KeyUsage DigitalSignature -KeyExportPolicy Exportable -HashAlgorithm SHA256 `
  -TextExtension @("2.5.29.37={text}1.3.6.1.5.5.7.3.3,1.3.6.1.4.1.311.10.3.5") `
  -CertStoreLocation "Cert:\LocalMachine\My" -NotAfter (Get-Date).AddYears(5)

$pw = ConvertTo-SecureString -String "GameViewerVDD!" -Force -AsPlainText
Export-Certificate -Cert $root -FilePath "$out\root.cer" | Out-Null
Export-Certificate -Cert $leaf -FilePath "$out\leaf.cer" | Out-Null
Export-PfxCertificate -Cert $leaf -FilePath "$out\leaf.pfx" -Password $pw | Out-Null
Export-PfxCertificate -Cert $root -FilePath "$out\root.pfx" -Password $pw | Out-Null

Import-Certificate -FilePath "$out\root.cer" -CertStoreLocation "Cert:\LocalMachine\Root" | Out-Null
Import-Certificate -FilePath "$out\leaf.cer" -CertStoreLocation "Cert:\LocalMachine\TrustedPublisher" | Out-Null
Write-Output ("ROOT=" + $root.Thumbprint)
Write-Output ("LEAF=" + $leaf.Thumbprint)
