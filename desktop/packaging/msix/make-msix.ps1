# Packs the Windows app folder (gradle createDistributable) as an MSIX for the Microsoft Store.
# The Store signs MSIX packages itself after review, so this package is not signed here.
# Identity comes from Partner Center (Apps and games → Huefin → Product identity), set as repository variables:
#   MSIX_IDENTITY_NAME   e.g. 12345DaGoobter.Huefin       (Package/Identity/Name)
#   MSIX_PUBLISHER       e.g. CN=1A2B3C4D-....            (Package/Identity/Publisher)
#   MSIX_PUBLISHER_NAME  e.g. DaGoobter                   (Package/Properties/PublisherDisplayName)
param([string]$AppDir, [string]$Version, [string]$Out)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$name = if ($env:MSIX_IDENTITY_NAME) { $env:MSIX_IDENTITY_NAME } else { 'Huefin.Huefin' }
$publisher = if ($env:MSIX_PUBLISHER) { $env:MSIX_PUBLISHER } else { 'CN=Huefin' }
$publisherName = if ($env:MSIX_PUBLISHER_NAME) { $env:MSIX_PUBLISHER_NAME } else { 'Huefin' }
if (-not $env:MSIX_IDENTITY_NAME) { Write-Warning 'MSIX_IDENTITY_NAME is not set: this MSIX has placeholder identity and the Store will refuse it.' }

# Store versions are four numbers and the last must be 0.
$parts = ($Version -split '\.') + @('0', '0', '0')
$msixVersion = "$($parts[0]).$($parts[1]).$($parts[2]).0"

$root = Join-Path $env:RUNNER_TEMP 'msix-root'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
Copy-Item $AppDir $root -Recurse
New-Item -ItemType Directory (Join-Path $root 'Assets') | Out-Null

# Tiles and icons from the app icon (transparent background, icon centred).
$icon = [System.Drawing.Image]::FromFile((Resolve-Path 'src/main/resources/huefin.png'))
function Save-Tile([int]$w, [int]$h, [double]$fill, [string]$file) {
    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = 'HighQualityBicubic'; $g.Clear([System.Drawing.Color]::Transparent)
    $s = [int]([Math]::Min($w, $h) * $fill)
    $g.DrawImage($icon, [int](($w - $s) / 2), [int](($h - $s) / 2), $s, $s)
    $bmp.Save((Join-Path $root "Assets\$file"), [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
}
Save-Tile 44 44 1.0 'Square44x44Logo.png'
Save-Tile 256 256 1.0 'Square44x44Logo.targetsize-256_altform-unplated.png'
Save-Tile 48 48 1.0 'Square44x44Logo.targetsize-48_altform-unplated.png'
Save-Tile 150 150 0.66 'Square150x150Logo.png'
Save-Tile 310 150 0.66 'Wide310x150Logo.png'
Save-Tile 50 50 1.0 'StoreLogo.png'
$icon.Dispose()

@"
<?xml version="1.0" encoding="utf-8"?>
<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
         xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10"
         xmlns:rescap="http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities"
         IgnorableNamespaces="uap rescap">
  <Identity Name="$name" Publisher="$publisher" Version="$msixVersion" ProcessorArchitecture="x64" />
  <Properties>
    <DisplayName>Huefin</DisplayName>
    <PublisherDisplayName>$publisherName</PublisherDisplayName>
    <Logo>Assets\StoreLogo.png</Logo>
  </Properties>
  <Dependencies>
    <TargetDeviceFamily Name="Windows.Desktop" MinVersion="10.0.17763.0" MaxVersionTested="10.0.26100.0" />
  </Dependencies>
  <Resources>
    <Resource Language="en-us" />
  </Resources>
  <Applications>
    <Application Id="Huefin" Executable="Huefin.exe" EntryPoint="Windows.FullTrustApplication">
      <uap:VisualElements DisplayName="Huefin" Description="Huefin, a Jellyfin client for your movies, shows, music and live TV"
                          BackgroundColor="transparent" Square150x150Logo="Assets\Square150x150Logo.png" Square44x44Logo="Assets\Square44x44Logo.png">
        <uap:DefaultTile Wide310x150Logo="Assets\Wide310x150Logo.png" />
      </uap:VisualElements>
    </Application>
  </Applications>
  <Capabilities>
    <Capability Name="internetClient" />
    <Capability Name="privateNetworkClientServer" />
    <rescap:Capability Name="runFullTrust" />
  </Capabilities>
</Package>
"@ | Set-Content -Encoding UTF8 (Join-Path $root 'AppxManifest.xml')

$makeappx = Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin\*\x64\makeappx.exe' | Sort-Object FullName -Descending | Select-Object -First 1
if (-not $makeappx) { throw 'makeappx.exe (Windows SDK) not found' }
& $makeappx.FullName pack /o /h SHA256 /d $root /p $Out
if ($LASTEXITCODE -ne 0) { throw "makeappx failed ($LASTEXITCODE)" }
Write-Host "Packed $Out  (identity $name, version $msixVersion)"
