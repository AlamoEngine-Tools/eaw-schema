# Updates the baselineHash field in schema/eaw/_index.json.
# Run after any schema YAML file changes. Safe to run as a git pre-commit hook.
#
# The hash covers the files as git stores them - the blobs in the index, in manifest order - never the
# working copy, whose line endings depend on the author's platform and settings. Those blobs are what a
# release tag holds and what raw.githubusercontent.com serves, so a consumer that hashes what it downloads
# gets the same value. Stage a changed file before running this by hand; as a pre-commit hook the index is
# already what is being committed.
#
#   -Check   compare only: exit 1 when the committed baselineHash differs from the hash of the blobs.
#            The validate-schema workflow runs this, on every pull request and before every release.

param([switch]$Check)

$ErrorActionPreference = "Stop"
$root = Join-Path $PSScriptRoot "eaw"
$indexPath = Join-Path $root "_index.json"

$index = Get-Content $indexPath -Raw | ConvertFrom-Json

# The rewrite below reconstructs the manifest from a fixed field list, so anything not named there
# is dropped. schemaVersion is load-bearing (the server refuses a schema whose MAJOR it does not
# support), so fail loudly rather than silently emitting a manifest without it.
if (-not $index.schemaVersion) {
    throw "schemaVersion missing from $indexPath - add it before running this script."
}

$allRels = @($index.tags) + @($index.types) + @($index.kinds) + @($index.enums) + @($index.hardcoded) +
    @($index.meta) + @($index.references)

# A file's bytes as staged: `git cat-file blob :<path>`, read raw so no line ending is translated.
function Get-StagedBytes([string]$rel) {
    $psi = [System.Diagnostics.ProcessStartInfo]::new("git")
    foreach ($arg in @("cat-file", "blob", ":eaw/$rel")) { $psi.ArgumentList.Add($arg) }
    $psi.WorkingDirectory = $PSScriptRoot
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $process = [System.Diagnostics.Process]::Start($psi)
    $buffer = [System.IO.MemoryStream]::new()
    $process.StandardOutput.BaseStream.CopyTo($buffer)
    $errors = $process.StandardError.ReadToEnd()
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) {
        throw "eaw/$rel is listed in _index.json but not in the git index: $errors"
    }
    return , $buffer.ToArray()
}

$sha = [System.Security.Cryptography.IncrementalHash]::CreateHash(
    [System.Security.Cryptography.HashAlgorithmName]::SHA256)
foreach ($rel in $allRels) {
    $sha.AppendData((Get-StagedBytes $rel))
}
$hash = [System.Convert]::ToHexString($sha.GetHashAndReset()).ToLower()

if ($index.baselineHash -eq $hash) {
    Write-Host "baselineHash unchanged: $hash"
    exit 0
}

if ($Check) {
    Write-Host "baselineHash in eaw/_index.json is $($index.baselineHash)"
    Write-Host "the files as committed hash to   $hash"
    Write-Host "Run UpdateSchemaHash.ps1 and commit eaw/_index.json."
    exit 1
}

$json = [ordered]@{
    schemaVersion = $index.schemaVersion
    types         = $index.types
    kinds         = @($index.kinds)
    tags          = $index.tags
    enums         = $index.enums
    hardcoded     = $index.hardcoded
    meta          = $index.meta
    references    = @($index.references)
    baselineHash  = $hash
} | ConvertTo-Json -Depth 3
# LF on every platform, as .gitattributes keeps every text file.
[System.IO.File]::WriteAllText($indexPath, ($json -replace "`r`n", "`n") + "`n",
    [System.Text.UTF8Encoding]::new($false))

git add $indexPath
Write-Host "baselineHash updated: $hash"
