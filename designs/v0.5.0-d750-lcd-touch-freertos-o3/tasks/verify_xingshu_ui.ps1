[CmdletBinding()]
param(
    [string]$VcVars = "D:\VS\VC\Auxiliary\Build\vcvars64.bat",
    [string]$Evidence
)
$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$DemoRoot = Join-Path $ProjectRoot "software\freertos_demo"
if ([string]::IsNullOrWhiteSpace($Evidence)) {
    $Evidence = Join-Path $ProjectRoot "evidence\host_verify"
}
$TestCard = Join-Path $Evidence "test_card"
New-Item -ItemType Directory -Force -Path $TestCard | Out-Null
# Mutations are confined to this copy; never point tests at a physical SD.
Copy-Item -LiteralPath (Join-Path $ProjectRoot "..\sdcard\xingshu_v2\SYSTEM") -Destination $TestCard -Recurse -Force
if (-not (Test-Path -LiteralPath $VcVars)) { throw "MSVC environment was not found: $VcVars" }
$Source = Join-Path $DemoRoot "tests\host_ui_test.c"
$Exe = Join-Path $Evidence "host_ui_test.exe"
$Obj = Join-Path $Evidence "host_ui_test.obj"
$Compile = 'call "{0}" >nul && cl /nologo /std:c11 /utf-8 /W3 /Od /I "{1}" /I "{2}" /I "{6}" /Fo"{3}" /Fe"{4}" "{5}"' -f $VcVars, (Join-Path $DemoRoot "tests\host_stubs"), (Join-Path $DemoRoot "app"), $Obj, $Exe, $Source, (Join-Path $DemoRoot "benchmark")
& cmd.exe /d /c $Compile
if ($LASTEXITCODE -ne 0) { throw "Host compiler failed: $LASTEXITCODE" }
& $Exe $TestCard $Evidence 2>&1 | Tee-Object -FilePath (Join-Path $Evidence "host_test.log")
if ($LASTEXITCODE -ne 0) { throw "Host GUI tests failed: $LASTEXITCODE" }
& python (Join-Path $PSScriptRoot "render_ui_host_check.py") $Evidence
if ($LASTEXITCODE -ne 0) { throw "Host frame verification failed: $LASTEXITCODE" }
