# Builds cd32load from this folder: powershell -File build.ps1
# Needs vasm (vasmm68k_mot), vlink and the NDK 3.2 includes: set the paths below.

$ErrorActionPreference = "Stop"

$Asm        = "C:\Users\BGrom\Desktop\AMIGA\cd32-dev-tools\vasmm68k_mot.exe"
$Link       = "C:\Users\BGrom\Desktop\AMIGA\cd32-dev-tools\vlink.exe"
$NdkInclude = "C:\Users\BGrom\Desktop\AMIGA\Zone\AmigaOS3.2CD\NDK3.2\Include_I"

$Root = $PSScriptRoot
$Src  = Join-Path $Root "src"
$Obj  = Join-Path $Root "obj"
$Bin  = Join-Path $Root "bin"

function Run-Tool($Exe, [string[]]$ToolArgs, $WorkDir) {
    Push-Location $WorkDir
    try {
        & $Exe @ToolArgs
        if ($LASTEXITCODE -ne 0) { throw "Failed ($LASTEXITCODE): $Exe $($ToolArgs -join ' ')" }
    } finally { Pop-Location }
}

New-Item -ItemType Directory -Path $Obj -Force | Out-Null
New-Item -ItemType Directory -Path $Bin -Force | Out-Null

$RootI = ($Root -replace "\\", "/")
$NdkI  = ($NdkInclude -replace "\\", "/")

$Common = @(
    "-I$RootI",
    "-I$RootI/deps/whdload_v20",
    "-I$RootI/deps/ndk39_override",
    "-I$RootI/lvo",
    "-I$NdkI",
    "-x", "-Fhunk", "-nosym"
)

# main program
$MainFlags = @("-phxass") + $Common + @("-DCACHE_LBA_ALL", "main.asm", "-o", (Join-Path $Obj "main.o"))

# loaders (CDAUDIO_AKIKO_DMA must match reloc.o)
$LoaderFlags = @("-no-opt") + $Common + @("-DCDAUDIO_AKIKO_DMA", "-DCACHE_LBA_ALL", "loaders.asm", "-o", (Join-Path $Obj "loaders.o"))

# resident part (WHDLoad emulation, CD audio over Akiko DMA, CDDA resume)
$RelocFlags = @("-phxass") + $Common + @(
    "-DCDAUDIO_RESUME_AFTER_DATA",
    "-DCDAUDIO_RESUME_STOP_SUBQ_CAPTURE",
    "-DCDAUDIO_RESUME_STRICT_SUBQ",
    "-DCDAUDIO_RESUME_HW_END_LOOP_TEST",
    "-DCDAUDIO_AKIKO_DMA",
    "-DCACHE_LBA_ALL",
    "-opt-allbra",
    "reloc.asm", "-o", (Join-Path $Obj "reloc.o")
)

Write-Host "Building cd32load..."
Run-Tool $Asm $MainFlags $Src
Run-Tool $Asm $LoaderFlags $Src
Run-Tool $Asm $RelocFlags $Src

$Out = Join-Path $Bin "cd32load"
& $Link -o $Out (Join-Path $Obj "main.o") (Join-Path $Obj "reloc.o") (Join-Path $Obj "loaders.o")
if ($LASTEXITCODE -ne 0) { throw "vlink failed ($LASTEXITCODE)" }

Write-Host "Output: $Out ($((Get-Item -LiteralPath $Out).Length) bytes)"
