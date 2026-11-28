param([Parameter(Mandatory = $true)][string]$Godot)

$ErrorActionPreference = 'Stop'
$repository = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$checkDirectory = Join-Path $repository ('.tweenimation-check-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $checkDirectory | Out-Null
try {
    Copy-Item -LiteralPath (Join-Path $repository 'addons') -Destination $checkDirectory -Recurse
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'source_timeline.gd') -Destination (Join-Path $checkDirectory 'check.gd')
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'on_tween_invalid.gd') -Destination (Join-Path $checkDirectory 'invalid_check.gd')
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'performance_probe.gd') -Destination (Join-Path $checkDirectory 'performance_probe.gd')
    $project = Join-Path $checkDirectory 'project.godot'
    @'
[application]
config/name="Tweenimation source regression checks"
[rendering]
renderer/rendering_method="gl_compatibility"
'@ | Set-Content -LiteralPath $project -Encoding utf8
    $output = & $Godot --headless --path $checkDirectory --editor --import --quit 2>&1
    if ($LASTEXITCODE -ne 0 -or ($output | Select-String 'SCRIPT ERROR|^ERROR:')) { throw ($output -join "`n") }
    $pluginPath = Join-Path $checkDirectory 'addons/tween_animation/editor/plugin.gd'
    $pluginText = Get-Content -LiteralPath $pluginPath -Raw
    $pluginText = [regex]::Replace($pluginText, '(?m)^\t_selection_changed\(\)\r?$', "`t_selection_changed()`n`t_run_layout_probe.call_deferred()")
    $pluginText += Get-Content -LiteralPath (Join-Path $PSScriptRoot 'editor_layout_probe.txt') -Raw
    [IO.File]::WriteAllText($pluginPath, $pluginText, [Text.UTF8Encoding]::new($false))
    Add-Content -LiteralPath $project -Value "`n[editor_plugins]`nenabled=PackedStringArray(`"res://addons/tween_animation/plugin.cfg`")" -Encoding utf8
    $output = & $Godot --headless --path $checkDirectory --editor --quit-after 60 2>&1
    if ($LASTEXITCODE -ne 0 -or ($output | Select-String 'SCRIPT ERROR|^ERROR:')) { throw ($output -join "`n") }
    if (-not ($output | Select-String 'EDITOR_LAYOUT_FAILURES=0')) { throw ('Editor layout probe did not pass: ' + ($output -join "`n")) }
    Write-Output 'EDITOR_LAYOUT_FAILURES=0'
    $output = & $Godot --headless --path $checkDirectory --script res://check.gd 2>&1
    $output | Write-Output
    if ($LASTEXITCODE -ne 0 -or ($output | Select-String 'SCRIPT ERROR|^ERROR:') -or -not ($output | Select-String 'SOURCE_CHECK_FAILURES=0')) { throw 'Source regression checks failed.' }
    $output = & $Godot --headless --path $checkDirectory --script res://invalid_check.gd 2>&1
    $unexpected = $output | Select-String 'SCRIPT ERROR|^ERROR:' | Where-Object { $_.Line -notmatch '^ERROR: on_tween\(\):' }
    $expected = @($output | Select-String '^ERROR: on_tween\(\):')
    if ($LASTEXITCODE -ne 0 -or $unexpected -or $expected.Count -ne 5 -or -not ($output | Select-String 'ON_TWEEN_INVALID_FAILURES=0')) { throw ($output -join "`n") }
    Write-Output 'ON_TWEEN_INVALID_FAILURES=0 (5 expected validation errors confirmed)'

    $output = & $Godot --headless --path $checkDirectory --script res://performance_probe.gd 2>&1
    $output | Write-Output
    if ($LASTEXITCODE -ne 0 -or ($output | Select-String 'SCRIPT ERROR|^ERROR:')) { throw 'Analysis benchmark failed.' }

}
finally {
    $resolvedCheck = (Resolve-Path -LiteralPath $checkDirectory).Path
    if ($resolvedCheck.StartsWith($repository + [IO.Path]::DirectorySeparatorChar) -and (Split-Path $resolvedCheck -Leaf).StartsWith('.tweenimation-check-')) {
        Remove-Item -LiteralPath $resolvedCheck -Recurse -Force
    }
}
