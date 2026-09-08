# bench_monitor.ps1
# Samples CPU / memory / GPU / throttle of a Godot benchmark process at fixed interval.
# Uses only built-in Windows performance counters (no external tools).
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File bench_monitor.ps1 `
#       -ProcessId <godot pid> -OutCsv D:\path\monitor.csv [-IntervalSec 1.0] [-GpuEvery 2]
# Idle baseline (no process, fixed N samples, ProcessId=0):
#   ... -ProcessId 0 -MaxSamples 8 -OutCsv D:\path\idle.csv
#
# NOTE: keep this file ASCII-only. PowerShell 5.1 decodes BOM-less .ps1 as the
# system ANSI codepage; non-ASCII comments can corrupt parsing.

param(
	[int]$ProcessId = 0,
	[string]$ProcessName = "",
	[string]$OutCsv = "",
	[double]$IntervalSec = 1.0,
	[int]$GpuEvery = 2,
	[int]$MaxSamples = 0
)

$ErrorActionPreference = 'SilentlyContinue'
$logical = [Environment]::ProcessorCount

$counterCache = @{}

function Get-CachedCounter([string]$category, [string]$counter, [string]$instance) {
	$key = "$category|$counter|$instance"
	if (-not $counterCache.ContainsKey($key)) {
		$c = New-Object System.Diagnostics.PerformanceCounter($category, $counter, $instance)
		$null = $c.NextValue()
		$counterCache[$key] = $c
	}
	return $counterCache[$key]
}

function Read-Counter([string]$category, [string]$counter, [string]$instance) {
	$c = Get-CachedCounter $category $counter $instance
	try { return [double]$c.NextValue() } catch { return -1.0 }
}

$script:gpuEngineCounters = @()
$script:gpuMemDedCounters = @()
$script:gpuMemShdCounters = @()
$script:gpuCountersReady = $false

function Init-GpuCounters([int]$pidFilter) {
	$eng = New-Object System.Collections.Generic.List[object]
	$ded = New-Object System.Collections.Generic.List[object]
	$shd = New-Object System.Collections.Generic.List[object]
	try {
		if ([System.Diagnostics.PerformanceCounterCategory]::Exists('GPU Engine')) {
			$cat = New-Object System.Diagnostics.PerformanceCounterCategory('GPU Engine')
			foreach ($n in @($cat.GetInstanceNames())) {
				if ($pidFilter -gt 0 -and $n -notlike "pid_${pidFilter}_*") { continue }
				if ($n -notlike '*_engtype_3D') { continue }
				$c = New-Object System.Diagnostics.PerformanceCounter('GPU Engine','Utilization Percentage',$n)
				$null = $c.NextValue()
				$eng.Add($c)
			}
		}
	} catch { }
	try {
		if ([System.Diagnostics.PerformanceCounterCategory]::Exists('GPU Adapter Memory')) {
			$cat = New-Object System.Diagnostics.PerformanceCounterCategory('GPU Adapter Memory')
			foreach ($n in @($cat.GetInstanceNames())) {
				try {
					$d = New-Object System.Diagnostics.PerformanceCounter('GPU Adapter Memory','Dedicated Usage',$n)
					$null = $d.NextValue()
					$s = New-Object System.Diagnostics.PerformanceCounter('GPU Adapter Memory','Shared Usage',$n)
					$null = $s.NextValue()
					$ded.Add($d); $shd.Add($s)
				} catch { }
			}
		}
	} catch { }
	$script:gpuEngineCounters = $eng.ToArray()
	$script:gpuMemDedCounters = $ded.ToArray()
	$script:gpuMemShdCounters = $shd.ToArray()
	$script:gpuCountersReady = $true
}

$rows = New-Object System.Collections.Generic.List[object]
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$prevProcCpu = 0.0
$prevWall = 0.0

$proc = $null
$lookbackSec = 60
if ($ProcessId -gt 0) {
	$proc = Get-Process -Id $ProcessId -ErrorAction SilentlyContinue
}
if (-not $proc -and $ProcessName) {
	$since = (Get-Date).AddSeconds(-$lookbackSec)
	$cands = @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue) | Sort-Object StartTime -Descending
	foreach ($c in $cands) {
		if ($c.StartTime -ge $since) { $proc = $c; break }
	}
}
$hasProc = ($null -ne $proc)
if ($hasProc) { $ProcessId = $proc.Id }
if (-not $hasProc -and ($ProcessName -or $ProcessId -gt 0)) {
	Write-Output 'monitor: target process not found'
	exit 1
}
$sampleIdx = 0

while ($true) {
	if ($hasProc) {
		$proc = Get-Process -Id $ProcessId -ErrorAction SilentlyContinue
		if (-not $proc) { break }
		if ($proc.HasExited) { break }
	}
	if ($MaxSamples -gt 0 -and $sampleIdx -ge $MaxSamples) { break }

	$nowWall = $sw.Elapsed.TotalSeconds
	$dt = $nowWall - $prevWall
	$row = [ordered]@{}
	$row.t_s = [math]::Round($nowWall, 3)
	$row.wall_iso = (Get-Date).ToString('o')

	$row.sys_cpu_pct = [math]::Round((Read-Counter 'Processor' '% Processor Time' '_Total'), 1)

	if ($hasProc) {
		$procCpu = $proc.TotalProcessorTime.TotalSeconds
		$pct = 0.0
		if ($prevWall -gt 0.0 -and $dt -gt 0.0) {
			$pct = ($procCpu - $prevProcCpu) / $dt / [double]$logical * 100.0
		}
		$row.godot_cpu_pct = [math]::Round($pct, 1)
		$row.godot_private_mb = [math]::Round($proc.PrivateMemorySize64 / 1MB, 1)
		$row.godot_ws_mb = [math]::Round($proc.WorkingSet64 / 1MB, 1)
		$prevProcCpu = $procCpu
	} else {
		$row.godot_cpu_pct = 0.0
		$row.godot_private_mb = 0.0
		$row.godot_ws_mb = 0.0
	}

	$row.avail_mem_mb = [math]::Round((Read-Counter 'Memory' 'Available MBytes' ''), 0)
	$row.cpu_perf_pct = [math]::Round((Read-Counter 'Processor Information' '% Processor Performance' '_Total'), 0)

	if ($GpuEvery -gt 0 -and ($sampleIdx % $GpuEvery -eq 0)) {
		if (-not $gpuCountersReady) { Init-GpuCounters $ProcessId }
		$g = 0.0; $dd = 0.0; $sd = 0.0
		foreach ($c in $script:gpuEngineCounters) { try { $g += [double]$c.NextValue() } catch { } }
		foreach ($c in $script:gpuMemDedCounters) { try { $dd += [double]$c.NextValue() } catch { } }
		foreach ($c in $script:gpuMemShdCounters) { try { $sd += [double]$c.NextValue() } catch { } }
		$row.gpu_3d_pct = [math]::Round($g, 1)
		$row.gpu_dedicated_mb = [math]::Round($dd / 1MB, 1)
		$row.gpu_shared_mb = [math]::Round($sd / 1MB, 1)
	} else {
		$row.gpu_3d_pct = $null
		$row.gpu_dedicated_mb = $null
		$row.gpu_shared_mb = $null
	}

	$rows.Add([pscustomobject]$row)
	$sampleIdx++
	$prevWall = $nowWall

	Start-Sleep -Milliseconds ([int]($IntervalSec * 1000))
}

function Col-Samples($name) {
	return @($rows | Where-Object { $null -ne $_.$name } | ForEach-Object { [double]$_.$name })
}

function Col-Stats($vals) {
	if ($vals.Count -eq 0) { return @{ count = 0; mean = 0.0; p95 = 0.0; max = 0.0 } }
	$s = @($vals | Sort-Object)
	$mean = ($vals | Measure-Object -Average).Average
	$idx = [math]::Min([int][math]::Floor(0.95 * ($s.Count - 1)), $s.Count - 1)
	return @{ count = $s.Count; mean = [math]::Round($mean, 2); p95 = [math]::Round($s[$idx], 2); max = [math]::Round($s[-1], 2) }
}

if ($rows.Count -gt 0) {
	if ($OutCsv) {
		$rows | Export-Csv -NoTypeInformation -Path $OutCsv -Encoding UTF8
		$summ = [ordered]@{}
		foreach ($col in @('sys_cpu_pct', 'godot_cpu_pct', 'godot_private_mb', 'godot_ws_mb', 'avail_mem_mb', 'cpu_perf_pct', 'gpu_3d_pct')) {
			$summ[$col] = Col-Stats (Col-Samples $col)
		}
		$summ['t_sample_s'] = $rows[0].t_s
		$summ['t_last_s'] = $rows[$rows.Count - 1].t_s
		$summ['samples'] = $rows.Count
		$jsonPath = "$OutCsv.summary.json"
		$summ | ConvertTo-Json -Depth 4 | Set-Content -Path $jsonPath -Encoding UTF8
		Write-Output ("monitor done samples={0} json={1}" -f $rows.Count, $jsonPath)
	} else {
		$rows | Format-Table -AutoSize | Out-String | Write-Output
	}
} else {
	Write-Output 'monitor: no samples collected'
}

foreach ($c in $counterCache.Values) { try { $c.Dispose() } catch {} }
