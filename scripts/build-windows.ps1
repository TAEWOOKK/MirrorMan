[CmdletBinding()]
param(
    [string]$MsysRoot = 'C:\msys64',
    [string]$Dotnet = 'dotnet',
    [string]$Output
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force $dist | Out-Null
if (!$Output) { $Output = Join-Path $dist 'MirrorMan-Windows-x64.zip' }
$Output = [System.IO.Path]::GetFullPath($Output)
New-Item -ItemType Directory -Force (Split-Path -Parent $Output) | Out-Null
$cache = Join-Path $root '.build\windows-downloads'
$work = Join-Path ([System.IO.Path]::GetTempPath()) ("mirrorman-windows-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $cache, $work | Out-Null

function Download-Verified($Name, $Uri, $Hash) {
    $file = Join-Path $cache $Name
    if (!(Test-Path $file)) {
        $partial = Join-Path $work $Name
        curl.exe -fSL --retry 2 $Uri -o $partial
        if ($LASTEXITCODE) { throw "Could not download $Name" }
        if ((Get-FileHash $partial -Algorithm SHA256).Hash -ne $Hash) { throw "Invalid checksum for $Name" }
        Move-Item $partial $file
    }
    if ((Get-FileHash $file -Algorithm SHA256).Hash -ne $Hash) { throw "Invalid checksum for $Name" }
    return $file
}

try {
    $bash = Join-Path $MsysRoot 'usr\bin\bash.exe'
    if (!(Test-Path $bash)) { throw "MSYS2 was not found in $MsysRoot." }
    $source = Download-Verified 'scrcpy-5.1.tar.gz' 'https://codeload.github.com/Genymobile/scrcpy/tar.gz/refs/tags/v5.1' 'af919613f5676cd5310e5b0a4a9bbf58f8f34dd35ff34f00d3ba5f2d93958763'
    $origin = 'https://github.com/Genymobile/scrcpy/releases/download/v5.1/'
    $server = Download-Verified 'scrcpy-server-v5.1' ($origin + 'scrcpy-server-v5.1') '7adb82c9634e015df3b34d7eef44a2a0fde4cd2a5d302a886e438e47f15c1739'
    $runtime = Download-Verified 'scrcpy-win64-v5.1.zip' ($origin + 'scrcpy-win64-v5.1.zip') 'c605b06a5875f54dcceecc499dcee0eca0e3102ecfacf738660c12dbcbdc78d4'

    $env:MSYSTEM = 'MINGW64'
    $env:CHERE_INVOKING = '1'
    $env:MIRRORMAN_SOURCE_ARCHIVE = $source
    $env:MIRRORMAN_SERVER_FILE = $server
    $env:MIRRORMAN_WINDOWS_WORK = $work
    $env:MIRRORMAN_PATCH_FILE = Join-Path $root 'Engine\sideflip.patch'
    $engineScript = (Join-Path $PSScriptRoot 'build-windows-engine.sh').Replace('\', '/')
    & $bash -l $engineScript
    if ($LASTEXITCODE) { throw 'Could not build the patched scrcpy engine.' }

    $verify = Join-Path $work 'runtime-check'
    Expand-Archive -LiteralPath $runtime -DestinationPath $verify
    $verifyEngine = Join-Path $verify 'scrcpy-win64-v5.1\scrcpy.exe'
    $engine = Join-Path $work 'engine-build\app\scrcpy.exe'
    Copy-Item -Force $engine $verifyEngine
    & $verifyEngine --version
    if ($LASTEXITCODE) { throw 'Patched engine failed to load with the official runtime libraries.' }

    $bundle = Join-Path $work 'MirrorMan'
    & $Dotnet publish (Join-Path $root 'Windows\MirrorMan.Windows.csproj') -c Release -r win-x64 --self-contained true `
        -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:DebugType=None -o $bundle
    if ($LASTEXITCODE) { throw 'Could not build MirrorMan for Windows.' }
    $engineDir = Join-Path $bundle 'Engine'
    New-Item -ItemType Directory $engineDir | Out-Null
    Copy-Item $engine $engineDir
    Copy-Item (Join-Path $root 'Engine\LICENSE-scrcpy') $engineDir
    Copy-Item (Join-Path $root 'Windows\README.md') $bundle
    Copy-Item (Join-Path $root 'Windows\FEATURE-PARITY.md') $bundle
    $licenses = Join-Path $bundle 'Licenses'
    New-Item -ItemType Directory $licenses | Out-Null
    $dotnetRoot = Split-Path -Parent (Get-Command $Dotnet).Path
    Copy-Item (Join-Path $dotnetRoot 'LICENSE.txt') (Join-Path $licenses 'LICENSE-dotnet.txt')
    Copy-Item (Join-Path $dotnetRoot 'ThirdPartyNotices.txt') (Join-Path $licenses 'ThirdPartyNotices-dotnet.txt')
    Copy-Item (Join-Path $root 'Windows\LICENSE-QRCoder.txt') $licenses
    $artifact = Join-Path $work 'MirrorMan-Windows-x64.zip'
    tar.exe -a -cf $artifact -C $work MirrorMan
    if ($LASTEXITCODE) { throw 'Could not create the Windows download archive.' }
    Move-Item -Force $artifact $Output
    Write-Output "Built $Output"
}
finally {
    Remove-Item -LiteralPath $work -Recurse
}
