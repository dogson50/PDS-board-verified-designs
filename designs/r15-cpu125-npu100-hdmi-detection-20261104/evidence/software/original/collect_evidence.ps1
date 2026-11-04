$ErrorActionPreference = 'Stop'
$trialRoot = $PSScriptRoot
$parentRoot = Split-Path $trialRoot
$boardRoot = Join-Path $parentRoot 'P268_R15_BOARD_TEST_R1'
function File-Sha([string]$path) {
    return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Read-Uart([string]$label) {
    return Get-Content -LiteralPath (Join-Path $boardRoot "$label/uart.txt") -Raw
}
function Read-HexFields([string]$line) {
    $fields = [ordered]@{}
    foreach ($field in [regex]::Matches($line, '([a-z_]+)=([0-9a-f]+)(?=\s|$)')) {
        $fields[$field.Groups[1].Value] = [Convert]::ToUInt64($field.Groups[2].Value, 16)
    }
    return [pscustomobject]$fields
}
function Last-Status([string]$label) {
    $rows = [regex]::Matches((Read-Uart $label), 'NPU_STATUS[^\r\n]+')
    if (!$rows.Count) { throw "Missing NPU status: $label" }
    return Read-HexFields $rows[$rows.Count - 1].Value
}
$identity = Get-Content -LiteralPath (Join-Path $trialRoot 'FIRMWARE_RESULT.json') -Raw | ConvertFrom-Json
$local = Get-Content -LiteralPath (Join-Path $trialRoot 'local_r2/RESULT.json') -Raw | ConvertFrom-Json
if ($local.status -ne 'PASS_LOCAL_CPU_HANDOFF_LABELS_SERVICE_UI_METRICS') { throw 'Local gate failed' }
foreach ($manifest in @($identity.sources, $local.sources, $local.tests)) {
    foreach ($entry in $manifest.PSObject.Properties) {
        if ((File-Sha $entry.Name) -ne $entry.Value) { throw "Source changed: $($entry.Name)" }
    }
}
$binary = Join-Path $trialRoot 'build_r2/FREERTOS.BIN'
if ((File-Sha $binary) -ne $identity.files.'FREERTOS.BIN'.sha256) { throw 'Firmware changed' }
$bit = Join-Path $parentRoot 'P267_R15_ROUTED_DELIVERY_R1/archive/colorbar2hdmi_ddr_test.sbit'
$bitSha = 'e150dc5b194721b997bbab0928aa8b5768a215725f185b2727ed959d9d293d36'
if ((File-Sha $bit) -ne $bitSha) { throw 'Frozen bitstream changed' }
$labels = @('cpu_page_final_reset_r1', 'cpu_page_final_download_r1',
    'cpu_page_final_stop_r1', 'cpu_page_final_autostop_loop_r1',
    'cpu_page_final_benchmark_r1', 'cpu_page_final_benchmark_complete_r1',
    'cpu_page_final_resume_r1', 'cpu_page_final_leave_stopped_r1',
    'cpu_page_final_idle_r1')
$sessions = [ordered]@{}
foreach ($label in $labels) {
    $dir = Join-Path $boardRoot $label
    $session = Get-Content -LiteralPath (Join-Path $dir 'RESULT.json') -Raw | ConvertFrom-Json
    if ($session.status -ne 'SESSION_COMPLETED_CHECK_UART' -or !$session.resources_released -or
        $session.bit_sha256 -ne $bitSha -or $session.flash_written -or $session.sd_written) {
        throw "Invalid board session: $label"
    }
    if ((File-Sha (Join-Path $dir 'uart.bin')) -ne $session.uart_sha256) { throw "UART changed: $label" }
    $text = Read-Uart $label
    if ($text -match 'FREERTOS_EXCEPTION|NPU_SD_LOAD_FAIL|APP_DDR_LOAD_FAIL|CM_OS_FAILED|CM_OS_NPU_DRAIN_TIMEOUT') {
        throw "Firmware fault: $label"
    }
    foreach ($row in [regex]::Matches($text, 'NPU_STATUS[^\r\n]+')) {
        $status = Read-HexFields $row.Value
        if ($status.error -or $status.video_error) { throw "NPU/video error: $label" }
    }
    $sessions[$label] = [ordered]@{ directory=$dir; uart_sha256=$session.uart_sha256
        result_sha256=(File-Sha (Join-Path $dir 'RESULT.json')) }
}
$download = Get-Content -LiteralPath (Join-Path $boardRoot 'cpu_page_final_download_r1/RESULT.json') -Raw | ConvertFrom-Json
if (!$download.firmware_downloaded -or $download.firmware_sha256 -ne (File-Sha $binary)) {
    throw 'Board firmware identity mismatch'
}
if ((Read-Uart 'cpu_page_final_download_r1') -notmatch 'NPU_SD_LOAD_OK bytes=00652e00' -or
    (Read-Uart 'cpu_page_final_download_r1') -notmatch 'NPU_R15_READY') { throw 'Startup failed' }
$stopped = Last-Status 'cpu_page_final_stop_r1'
$idle = Last-Status 'cpu_page_final_idle_r1'
if ($stopped.boxes -or $idle.boxes -or $idle.state -ne 1) { throw 'Stopped overlay is not empty/ready' }
$benchText = (Read-Uart 'cpu_page_final_benchmark_r1') + (Read-Uart 'cpu_page_final_benchmark_complete_r1')
$queued = $benchText.IndexOf('CM_OS_QUEUED stopping_npu=1')
$begin = $benchText.IndexOf('CM_OS_PERFORMANCE_BEGIN')
$pass = $benchText.IndexOf('CM_OS_BOTH_PASS')
if ($queued -lt 0 -or $begin -lt $queued -or $pass -lt $begin) { throw 'Benchmark handoff did not pass' }
$before = $benchText.Substring($queued, $begin - $queued)
$drain = [regex]::Matches($before, 'NPU_STATUS[^\r\n]+')
if (!$drain.Count -or (Read-HexFields $drain[$drain.Count - 1].Value).boxes) {
    throw 'No empty-overlay evidence before CPU measurement'
}
$runs = [ordered]@{}
foreach ($mode in @('performance', 'validation')) {
    $rows = [regex]::Matches($benchText, "CM_OS_RESULT mode=$mode [^\r\n]+")
    if (!$rows.Count) { throw "Missing CoreMark result: $mode" }
    $run = Read-HexFields $rows[$rows.Count - 1].Value
    if ($run.valid -ne 1 -or $run.irq_enabled_ok -ne 1 -or $run.ms -lt 10000) {
        throw "Invalid CoreMark result: $mode"
    }
    $runs[$mode] = $run
}
$resume = Last-Status 'cpu_page_final_resume_r1'
if (!$resume.samples -or !$resume.labels) { throw 'Inference restart did not pass' }
$result = [ordered]@{
    status='PASS_CPU_BENCHMARK_AUTOSTOP_AND_CLEAR_OVERLAY_ON_BOARD'
    date_local='2026-11-04'
    selected_firmware=$binary; selected_firmware_sha256=(File-Sha $binary)
    firmware_manifest_sha256=(File-Sha (Join-Path $trialRoot 'FIRMWARE_RESULT.json'))
    local_verification=(Join-Path $trialRoot 'local_r2/RESULT.json')
    local_verification_sha256=(File-Sha (Join-Path $trialRoot 'local_r2/RESULT.json'))
    bitstream_sha256=$bitSha
    rtl_changed=$false; cpu_rtl_changed=$false; bitstream_changed=$false
    flash_written=$false; sd_written=$false; git_pushed=$false
    publication_status='WAIT_FOR_USER_FINAL_SYSTEM_CONFIRMATION'
    user_visual_confirmation='User confirmed both boxes and class/confidence text disappeared after stop.'
    changes=@('CPU page start/stop inference controls.',
        'Benchmark requests safely drain NPU before either timed window.',
        'In-flight final frame commits an empty overlay when stopping.',
        'Labels stop after empty result publication; ongoing video refresh removes old pixels.')
    benchmark=$runs; stopped=$stopped; final_idle=$idle; resumed=$resume
    sessions=$sessions
    historical_evidence=[ordered]@{
        intermediate_user_touch_test='P268_R15_BOARD_TEST_R1/cpu_page_touch_test_r2'
        incomplete_warm_reload='P268_R15_BOARD_TEST_R1/cpu_page_download_r3'
        recovery='Reprogrammed identical frozen bit to FPGA SRAM, then downloaded selected firmware.'
    }
    limitations=@('Full-system Git upload is pending final user confirmation.',
        'CoreMark is the interactive CPU-page measurement with IRQ, touch and LCD updates enabled; home-page scores are not comparable.',
        'This fix does not change model accuracy or add temporal detection smoothing.',
        'Firmware is loaded over UART; existing SD autoboot firmware was not replaced.',
        'A warm CPU-only firmware reload while an old NPU task is active requires stopping it first or resetting the FPGA.')
}
$result | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $trialRoot 'RESULT.json') -Encoding ascii
Write-Output $result.status
$runs | ConvertTo-Json -Depth 4
