param(
    [ValidateSet("arm64-v8a", "x86_64", "all")]
    [string]$Abi = "all",
    [ValidateSet("debug", "release")]
    [string]$Profile = "release",
    [string]$OhosNativeDir = "C:\Huawei\command-line-tools\sdk\default\openharmony\native"
)

$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$ConcordDir = Join-Path $RepoRoot "concord"
$WrapperDir = Join-Path $RepoRoot ".build\ohos-wrappers"
$OutLibsRoot = Join-Path $RepoRoot "entry\libs"

if (-not (Test-Path (Join-Path $ConcordDir "Cargo.toml"))) {
    throw "concord submodule not found at $ConcordDir. Run: git submodule update --init concord"
}

$LlvmBin = Join-Path $OhosNativeDir "llvm\bin"
$Sysroot = Join-Path $OhosNativeDir "sysroot"
$CmakeBin = Join-Path $OhosNativeDir "build-tools\cmake\bin"
$ToolchainCmake = Join-Path $OhosNativeDir "build\cmake\ohos.toolchain.cmake"

$ClangExe = Join-Path $LlvmBin "clang.exe"
$ClangxxExe = Join-Path $LlvmBin "clang++.exe"
$ArExe = Join-Path $LlvmBin "llvm-ar.exe"

if (-not (Test-Path $ClangExe)) {
    throw "OHOS NDK clang.exe not found at $ClangExe"
}

New-Item -ItemType Directory -Force -Path $WrapperDir | Out-Null

# Ensure Cargo and NDK CMake/Ninja are on PATH
$CargoBin = Join-Path $env:USERPROFILE ".cargo\bin"
$env:PATH = "$CargoBin;$CmakeBin;$LlvmBin;$env:PATH"

$Targets = @()
if ($Abi -eq "arm64-v8a" -or $Abi -eq "all") {
    $Targets += @{
        Abi = "arm64-v8a"
        RustTarget = "aarch64-unknown-linux-ohos"
        ClangTarget = "aarch64-linux-ohos"
        OhosArch = "arm64-v8a"
        EnvKey = "aarch64_unknown_linux_ohos"
        UpperEnvKey = "AARCH64_UNKNOWN_LINUX_OHOS"
    }
}
if ($Abi -eq "x86_64" -or $Abi -eq "all") {
    $Targets += @{
        Abi = "x86_64"
        RustTarget = "x86_64-unknown-linux-ohos"
        ClangTarget = "x86_64-linux-ohos"
        OhosArch = "x86_64"
        EnvKey = "x86_64_unknown_linux_ohos"
        UpperEnvKey = "X86_64_UNKNOWN_LINUX_OHOS"
    }
}

foreach ($t in $Targets) {
    $ccWrapper = Join-Path $WrapperDir "$($t.RustTarget)-clang.cmd"
    $cxxWrapper = Join-Path $WrapperDir "$($t.RustTarget)-clang++.cmd"

    $llvmLibTarget = Join-Path $OhosNativeDir "llvm\lib\$($t.ClangTarget)"

    $ccContent = "@echo off`r`n`"$ClangExe`" -target $($t.ClangTarget) --sysroot=`"$Sysroot`" -L`"$llvmLibTarget`" -D__MUSL__ %*`r`n"
    $cxxContent = "@echo off`r`n`"$ClangxxExe`" -target $($t.ClangTarget) --sysroot=`"$Sysroot`" -L`"$llvmLibTarget`" -D__MUSL__ %*`r`n"

    [System.IO.File]::WriteAllText($ccWrapper, $ccContent, (New-Object System.Text.UTF8Encoding $false))
    [System.IO.File]::WriteAllText($cxxWrapper, $cxxContent, (New-Object System.Text.UTF8Encoding $false))

    [Environment]::SetEnvironmentVariable("BORING_BSSL_RUST_CPPLIB", "c++_static", "Process")
    [Environment]::SetEnvironmentVariable("CXXSTDLIB_$($t.EnvKey)", "c++_static", "Process")

    [Environment]::SetEnvironmentVariable("CC_$($t.EnvKey)", $ccWrapper, "Process")
    [Environment]::SetEnvironmentVariable("CXX_$($t.EnvKey)", $cxxWrapper, "Process")
    [Environment]::SetEnvironmentVariable("AR_$($t.EnvKey)", $ArExe, "Process")
    [Environment]::SetEnvironmentVariable("CARGO_TARGET_$($t.UpperEnvKey)_LINKER", $ccWrapper, "Process")
    [Environment]::SetEnvironmentVariable("CARGO_TARGET_$($t.UpperEnvKey)_AR", $ArExe, "Process")
    [Environment]::SetEnvironmentVariable("CMAKE_GENERATOR_$($t.EnvKey)", "Ninja", "Process")
    [Environment]::SetEnvironmentVariable("CMAKE_TOOLCHAIN_FILE_$($t.EnvKey)", $ToolchainCmake, "Process")
    [Environment]::SetEnvironmentVariable("OHOS_ARCH", $t.OhosArch, "Process")
    [Environment]::SetEnvironmentVariable("CMAKE_C_COMPILER_WORKS", "1", "Process")
    [Environment]::SetEnvironmentVariable("CMAKE_CXX_COMPILER_WORKS", "1", "Process")

    Write-Host "==> Building concord-ohos ($($t.Abi) / $($t.RustTarget) / $Profile)..." -ForegroundColor Cyan

    $cargoArgs = @("build", "--target", $t.RustTarget, "-p", "concord-ohos")
    if ($Profile -eq "release") {
        $cargoArgs += "--release"
    }

    Push-Location $ConcordDir
    try {
        & cargo @cargoArgs
        if ($LASTEXITCODE -ne 0) {
            throw "cargo build failed for $($t.RustTarget) with exit code $LASTEXITCODE"
        }
    } finally {
        Pop-Location
    }

    $srcSo = Join-Path $ConcordDir "target\$($t.RustTarget)\$Profile\libconcord_ohos.so"
    if (-not (Test-Path $srcSo)) {
        throw "Expected output not found: $srcSo"
    }

    $dstDir = Join-Path $OutLibsRoot $t.Abi
    New-Item -ItemType Directory -Force -Path $dstDir | Out-Null
    $dstSo = Join-Path $dstDir "libconcord.so"
    Copy-Item -Force $srcSo $dstSo

    $sizeMb = [math]::Round((Get-Item $dstSo).Length / 1MB, 2)
    Write-Host "==> Packaged $dstSo ($sizeMb MB)" -ForegroundColor Green
}
