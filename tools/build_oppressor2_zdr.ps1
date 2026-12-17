param(
    [string]$Gta6Dir = "",
    [string]$DonorDr = "",
    [string]$DonorTyp = "",
    [string]$OutDir = "",
    [string]$OpenRageCli = "",
    [string]$ViseDir = ""
)

$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($OutDir)) {
    $OutDir = Join-Path $ProjectRoot "mods\stream"
}

if ([string]::IsNullOrWhiteSpace($ViseDir) -and -not [string]::IsNullOrWhiteSpace($env:VISE_DIR)) {
    if (Test-Path $env:VISE_DIR) {
        $ViseDir = $env:VISE_DIR
    }
}
$StreamPropPy = if ([string]::IsNullOrWhiteSpace($ViseDir)) { "" } else { Join-Path $ViseDir "scripts\stream-prop\stream_prop.py" }
if ([string]::IsNullOrWhiteSpace($StreamPropPy) -or -not (Test-Path $StreamPropPy)) {
    throw "VISE scripts\stream-prop\stream_prop.py not found. Set `$env:VISE_DIR or pass -ViseDir <path-to-VISE>."
}

$ObjLod0 = Join-Path $ProjectRoot "assets_gtav\prepared\oppressor2_shell.obj"
$ObjLod1 = Join-Path $ProjectRoot "assets_gtav\prepared\oppressor2_shell_lod1.obj"
$ObjLod2 = Join-Path $ProjectRoot "assets_gtav\prepared\oppressor2_shell_lod2.obj"
if (-not (Test-Path $ObjLod0)) {
    throw "Missing $ObjLod0. Run tools\prepare_oppressor2_mesh.py first."
}

$DonorDir = Join-Path $ProjectRoot "assets_gtav\donor_tmp"
New-Item -ItemType Directory -Force -Path $DonorDir | Out-Null
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

if ([string]::IsNullOrWhiteSpace($DonorDr) -or [string]::IsNullOrWhiteSpace($DonorTyp)) {
    if ([string]::IsNullOrWhiteSpace($Gta6Dir) -and -not [string]::IsNullOrWhiteSpace($env:GTA6_DIR)) {
        $Gta6Dir = $env:GTA6_DIR
    }
    if ([string]::IsNullOrWhiteSpace($Gta6Dir)) {
        throw "Pass -Gta6Dir <path-to-GTA-VI> (or set `$env:GTA6_DIR) or provide both -DonorDr and -DonorTyp."
    }

    if ([string]::IsNullOrWhiteSpace($OpenRageCli)) {
        if (-not [string]::IsNullOrWhiteSpace($env:OPENRAGE_CLI) -and (Test-Path $env:OPENRAGE_CLI)) {
            $OpenRageCli = $env:OPENRAGE_CLI
        } else {
            $cmd = Get-Command openrage-cli -ErrorAction SilentlyContinue
            if ($cmd) {
                $OpenRageCli = $cmd.Source
            } else {
                $cmdAlt = Get-Command openrage -ErrorAction SilentlyContinue
                if ($cmdAlt) {
                    $OpenRageCli = $cmdAlt.Source
                }
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($OpenRageCli) -or -not (Test-Path $OpenRageCli)) {
        throw "openrage-cli / openrage executable not found. Install OpenRAGE, set `$env:OPENRAGE_CLI, or pass -OpenRageCli <path>."
    }

    Write-Host "[1/3] Extracting donor resources from GTA VI ($Gta6Dir) via $OpenRageCli..."
    $ExeName = [System.IO.Path]::GetFileNameWithoutExtension($OpenRageCli).ToLowerInvariant()
    if ($ExeName -eq "openrage") {
        & $OpenRageCli --game $Gta6Dir extract "levels.rpf/levels/americas/props/electronics/am_electronics.rpf/Prop_Am_Camera_Action_01a.#dr" -o $DonorDir
        & $OpenRageCli --game $Gta6Dir extract "levels.rpf/levels/americas/props/electronics/am_electronics_metadata.rpf/am_electronics.#typ" -o $DonorDir
    } else {
        $Gta6Exe = Get-ChildItem -Path $Gta6Dir -Filter "game_scarlett_master.exe" -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName
        if (-not $Gta6Exe) {
            $Gta6Exe = Get-ChildItem -Path $Gta6Dir -Filter "eboot.bin" -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName
        }
        $KeysFile = Join-Path $DonorDir "gta6_keys.bin"
        if ($Gta6Exe) {
            & $OpenRageCli keys gta6 --exe $Gta6Exe --out $KeysFile
        }
        & $OpenRageCli bulk --game $Gta6Dir --glob "**/*Prop_Am_Camera_Action_01a*" --flat --out $DonorDir
        & $OpenRageCli bulk --game $Gta6Dir --glob "**/*am_electronics.#typ" --flat --out $DonorDir
    }

    if ([string]::IsNullOrWhiteSpace($DonorDr)) {
        $DonorDr = Get-ChildItem -Path $DonorDir -Recurse -Filter "*Prop_Am_Camera_Action_01a*" -File -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName
    }
    if ([string]::IsNullOrWhiteSpace($DonorTyp)) {
        $DonorTyp = Get-ChildItem -Path $DonorDir -Recurse -Filter "*am_electronics*" -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match "typ$" } | Select-Object -First 1 -ExpandProperty FullName
    }
    if (-not $DonorDr -or -not $DonorTyp) {
        throw "Automatic donor extraction from $Gta6Dir failed. Open $Gta6Dir in OpenRAGE GUI, export Prop_Am_Camera_Action_01a.#dr and am_electronics.#typ, then run this script with -DonorDr <path> -DonorTyp <path>."
    }
}

Write-Host "[2/3] Compiling Oppressor Mk II shell to GTA VI RSC8 (.zdr + .ztyp)..."
$LodArgs = @()
if (Test-Path $ObjLod1) { $LodArgs += $ObjLod1 }
if (Test-Path $ObjLod2) { $LodArgs += $ObjLod2 }

$ArgsList = @(
    "-I", $StreamPropPy,
    "--obj", $ObjLod0,
    "--name", "oppressor2_shell",
    "--out", $OutDir,
    "--donor-dr", $DonorDr,
    "--donor-typ", $DonorTyp,
    "--stock-typ",
    "--palette",
    "chassis=4,1",
    "armor=0,3",
    "metal=1,1",
    "trim=3,1",
    "glow=1,4",
    "glass=0,2",
    "--lod-dist", "15,40,90,9998"
)
if ($LodArgs.Count -gt 0) {
    $ArgsList += "--lod-obj"
    $ArgsList += $LodArgs
}

python @ArgsList
if ($LASTEXITCODE -ne 0) {
    throw "stream_prop.py failed with exit code $LASTEXITCODE."
}

Remove-Item -Recurse -Force $DonorDir -ErrorAction SilentlyContinue

Write-Host "[3/3] Done! Generated files in:"
Write-Host "  $(Join-Path $OutDir 'addon\oppressor2_shell.zdr')"
Write-Host "  $(Join-Path $OutDir 'am_electronics.ztyp')"
Write-Host "For all 14 glossy paints and animated upper wings, run tools\build_oppressor2_glossy.py, then copy mods\stream\ to <game-runner>\mods\stream\."
