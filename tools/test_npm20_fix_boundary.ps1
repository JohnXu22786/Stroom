$ErrorActionPreference = "Stop"

$validatorPath = Join-Path $PSScriptRoot "test_npm20_fix.ps1"
$powershellPath = (Get-Process -Id $PID).Path
$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $tempRoot | Out-Null

function Invoke-Validator([string]$Path) {
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $powershellPath
    $startInfo.ArgumentList.Add("-NoProfile")
    $startInfo.ArgumentList.Add("-File")
    $startInfo.ArgumentList.Add($validatorPath)
    $startInfo.ArgumentList.Add("-WorkflowsPath")
    $startInfo.ArgumentList.Add($Path)
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $process = [System.Diagnostics.Process]::Start($startInfo)
    $process.WaitForExit()
    return $process.ExitCode
}

try {
    $workflowEnvPath = Join-Path $tempRoot "workflow-env"
    New-Item -ItemType Directory -Path $workflowEnvPath | Out-Null
    @(
        "name: test",
        "env:",
        "  FORCE_JAVASCRIPT_ACTIONS_TO_NODE24: true",
        "jobs:",
        "  build:",
        "    runs-on: ubuntu-latest",
        "    steps: []"
    ) | Set-Content -Path (Join-Path $workflowEnvPath "release.yml")
    Copy-Item (Join-Path $workflowEnvPath "release.yml") (Join-Path $workflowEnvPath "nightly-build.yml")

    $exitCode = Invoke-Validator $workflowEnvPath
    if ($exitCode -ne 0) {
        throw "Expected workflow-level env values to pass validation; exit code was $exitCode."
    }

    $jobEnvPath = Join-Path $tempRoot "job-env"
    New-Item -ItemType Directory -Path $jobEnvPath | Out-Null
    @(
        "name: test",
        "env:",
        "  OTHER_WORKFLOW_SETTING: value",
        "jobs:",
        "  build:",
        "    env:",
        "      FORCE_JAVASCRIPT_ACTIONS_TO_NODE24: true",
        "    runs-on: ubuntu-latest",
        "    steps: []"
    ) | Set-Content -Path (Join-Path $jobEnvPath "release.yml")
    Copy-Item (Join-Path $jobEnvPath "release.yml") (Join-Path $jobEnvPath "nightly-build.yml")

    $exitCode = Invoke-Validator $jobEnvPath
    if ($exitCode -ne 1) {
        throw "Expected job-level env values not to satisfy workflow env validation; exit code was $exitCode."
    }
} finally {
    Remove-Item -Path $tempRoot -Recurse -Force
}

Write-Host "NPM20 env boundary regression tests passed."
