param([Parameter(Mandatory = $true)][string]$Godot, [Parameter(Mandatory = $true)][string]$ProjectScripts)
$ErrorActionPreference = 'Stop'
$repository = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$comparisonDirectory = Join-Path $repository ('.tweenimation-perf-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $comparisonDirectory | Out-Null
try {
    Copy-Item -LiteralPath (Join-Path $repository 'addons') -Destination $comparisonDirectory -Recurse
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'performance_probe.gd') -Destination (Join-Path $comparisonDirectory 'benchmark.gd')
    @('[application]', 'config/name="Tweenimation parser benchmark"') | Set-Content -LiteralPath (Join-Path $comparisonDirectory 'project.godot') -Encoding utf8
    $output = & $Godot --headless --path $comparisonDirectory --editor --import --quit 2>&1
    if ($LASTEXITCODE -ne 0 -or ($output | Select-String 'SCRIPT ERROR|^ERROR:')) { throw ($output -join "`n") }
    $optimized = & $Godot --headless --path $comparisonDirectory --script res://benchmark.gd -- $ProjectScripts 2>&1
    if ($LASTEXITCODE -ne 0 -or ($optimized | Select-String 'SCRIPT ERROR|^ERROR:')) { throw ($optimized -join "`n") }
    foreach ($file in @('source_syntax.gd', 'tween_source.gd')) {
        $original = git -C $repository show "5ae89c2:addons/tween_animation/editor/$file"
        if ($LASTEXITCODE -ne 0) { throw 'Could not read baseline parser' }
        $baselineText = ($original -join "`n")
        # Apply the same numeric-input guard to isolate parser speed from the existing runtime error.
        if ($file -eq 'tween_source.gd') { $baselineText = $baselineText.Replace('parsed.ok and is_finite(float(parsed.value))', 'parsed.ok and (parsed.value is float or parsed.value is int) and is_finite(float(parsed.value))') }
        [IO.File]::WriteAllText((Join-Path $comparisonDirectory "addons/tween_animation/editor/$file"), $baselineText, [Text.UTF8Encoding]::new($false))
    }
    $baseline = & $Godot --headless --path $comparisonDirectory --script res://benchmark.gd -- $ProjectScripts 2>&1
    if ($LASTEXITCODE -ne 0 -or ($baseline | Select-String 'SCRIPT ERROR|^ERROR:')) { throw ($baseline -join "`n") }
    Write-Output ('BASELINE: ' + (($baseline | Select-String 'ANALYSIS_BENCHMARK_MS=') -join ''))
    Write-Output ('OPTIMIZED: ' + (($optimized | Select-String 'ANALYSIS_BENCHMARK_MS=') -join ''))
}
finally {
    $resolvedComparison = (Resolve-Path -LiteralPath $comparisonDirectory).Path
    if ($resolvedComparison.StartsWith($repository + [IO.Path]::DirectorySeparatorChar) -and (Split-Path $resolvedComparison -Leaf).StartsWith('.tweenimation-perf-')) {
        Remove-Item -LiteralPath $resolvedComparison -Recurse -Force
    }
}
