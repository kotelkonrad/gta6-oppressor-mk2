<#
.SYNOPSIS
Validates, tests, scans for forbidden proprietary paths/binaries, and packages a clean Oppressor Mk II release zip under `dist/`.
#>
[CmdletBinding()]
param(
    [string]$ViseRoot = $env:VISE_ROOT,
    [string]$OutDir = "dist"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $RepoRoot
try {
    if (-not $ViseRoot) {
        throw "Set -ViseRoot <path-to-VISE> or `$env:VISE_ROOT before running package_release.ps1."
    }
    $ViseRoot = (Resolve-Path $ViseRoot).Path
    $Validator = Join-Path $ViseRoot "scripts\validate-luau-scripts.py"
    $Manager = Join-Path $ViseRoot "scripts\vise-manage.py"
    if (-not (Test-Path $Validator)) { throw "Missing VISE validator: $Validator" }
    if (-not (Test-Path $Manager)) { throw "Missing VISE manager: $Manager" }

    Write-Host "[1/5] Running strict Luau static validation..."
    python $Validator --strict --check `
        "oppressor_mk2.luau" `
        "lib\oppressor_mk2_sim.luau" `
        "lib\oppressor_mk2_ptfx.luau" `
        "lib\oppressor_mk2_hud.luau" `
        "tests\oppressor_mk2_sim.test.luau" `
        "tests\oppressor_mk2.test.luau"
    if ($LASTEXITCODE -ne 0) { throw "Luau validation failed with exit code $LASTEXITCODE" }

    Write-Host "[2/5] Running automated offline & integration tests..."
    python $Manager test
    if ($LASTEXITCODE -ne 0) { throw "Automated test suite failed with exit code $LASTEXITCODE" }

    Write-Host "[3/5] Staging clean redistributable files..."
    $DistPath = Join-Path $RepoRoot $OutDir
    $StageDir = Join-Path $DistPath "stage_release"
    $ZipPath = Join-Path $DistPath "gta6-oppressor-mk2-release.zip"
    if (Test-Path $StageDir) { Remove-Item -Recurse -Force $StageDir }
    if (Test-Path $ZipPath) { Remove-Item -Force $ZipPath }
    New-Item -ItemType Directory -Force -Path $StageDir | Out-Null

    $CopyFiles = @(
        "oppressor_mk2.luau",
        "README.md",
        "AGENTS.md",
        "CREDITS.md",
        "GEMINI.md",
        "LICENSE",
        ".gitignore",
        "mods\stream\README.txt",
        "lib\oppressor_mk2_sim.luau",
        "lib\oppressor_mk2_ptfx.luau",
        "lib\oppressor_mk2_hud.luau",
        "tests\oppressor_mk2_sim.test.luau",
        "tests\oppressor_mk2.test.luau",
        "tools\prepare_oppressor2_mesh.py",
        "tools\prepare_oppressor2_audio.py",
        "tools\build_oppressor2_glossy.py",
        "tools\build_oppressor2_zdr.ps1",
        "tools\build_oppressor2_ui.py",
        "tools\build_oppressor2_cm_sfx.py",
        "tools\package_release.ps1"
    )
    foreach ($Rel in $CopyFiles) {
        $Src = Join-Path $RepoRoot $Rel
        if (Test-Path $Src) {
            $Dst = Join-Path $StageDir $Rel
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Dst) | Out-Null
            Copy-Item -Force $Src $Dst
        }
    }

    $UiDir = Join-Path $RepoRoot "oppressor_mk2_ui"
    if (Test-Path $UiDir) {
        $StageUi = Join-Path $StageDir "oppressor_mk2_ui"
        New-Item -ItemType Directory -Force -Path $StageUi | Out-Null
        Get-ChildItem -Path $UiDir -Filter "*.png" | ForEach-Object {
            Copy-Item -Force $_.FullName (Join-Path $StageUi $_.Name)
        }
    }

    Write-Host "[4/5] Scanning staged release for forbidden binaries or local paths..."
    $ForbiddenExt = @(".zdr", ".ztyp", ".zft", ".ztd", ".dgtex", ".yft", ".ytd", ".awc", ".rpf", ".#dr", ".#typ", ".bin", ".wav", ".ogg", ".opus", ".ttf", ".otf")
    $ForbiddenRegexes = @(
        '[A-Za-z]:\\Users\\[A-Za-z0-9._-]+\\',
        '\\SteamLibrary\\steamapps\\common\\',
        'vodka-win64',
        'CYBERLEEK',
        'gmail\.com'
    )

    $StagedFiles = Get-ChildItem -Path $StageDir -Recurse -File
    foreach ($File in $StagedFiles) {
        $Ext = $File.Extension.ToLowerInvariant()
        if ($ForbiddenExt -contains $Ext) {
            throw "Forbidden copyrighted/binary asset staged: $($File.FullName)"
        }
        if ($File.Name -eq "package_release.ps1") { continue }
        if ($Ext -in @(".luau", ".py", ".ps1", ".md", ".txt", ".json", ".cmd")) {
            $Content = Get-Content -Raw -Encoding UTF8 $File.FullName
            foreach ($Rx in $ForbiddenRegexes) {
                if ([regex]::IsMatch($Content, $Rx, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
                    throw "Forbidden machine path pattern '$Rx' found in $($File.FullName)"
                }
            }
        }
    }

    Write-Host "[5/5] Creating release archive..."
    Compress-Archive -Path "$StageDir\*" -DestinationPath $ZipPath -Force
    Remove-Item -Recurse -Force $StageDir

    $Hash = (Get-FileHash -Algorithm SHA256 $ZipPath).Hash
    $Item = Get-Item $ZipPath
    Write-Host ("Release packaged: {0} ({1:N0} bytes, {2} files)" -f $Item.FullName, $Item.Length, $StagedFiles.Count)
    Write-Host ("SHA256: {0}" -f $Hash)
}
finally {
    Pop-Location
}
