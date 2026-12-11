<#
.SYNOPSIS
  Inventorie les installations Python d'orjson et, avec -Remediate, les remplace par meteorjson.
.NOTES
  Non testé sur un parc réel. Valider d'abord en mode audit sur une machine pilote.
#>
[CmdletBinding()]
param(
  [string[]]$Roots = @('C:\Users', 'C:\Program Files', 'C:\ProgramData'),
  [switch]$Remediate,
  [string]$Requirement = 'meteorjson',
  [string]$Report = (Join-Path $env:ProgramData 'orjson-audit.csv')
)

$results = foreach ($root in $Roots) {
  if (-not (Test-Path $root)) { continue }

  Get-ChildItem -Path $root -Recurse -Directory -Filter 'orjson-*.dist-info' -ErrorAction SilentlyContinue |
    ForEach-Object {
      $sitePackages = $_.Parent.FullName
      $baseDir      = Split-Path (Split-Path $sitePackages -Parent) -Parent
      $python       = @(
        (Join-Path $baseDir 'Scripts\python.exe'),
        (Join-Path $baseDir 'python.exe')
      ) | Where-Object { Test-Path $_ } | Select-Object -First 1

      $status     = 'AUDIT'
      $requiredBy = ''

      if (-not $python) {
        $status = 'NO_INTERPRETER'
      }
      elseif ($Remediate) {
        $show = & $python -m pip show orjson 2>&1
        $line = $show | Where-Object { $_ -match '^Required-by:' } | Select-Object -First 1
        if ($line) { $requiredBy = ($line -replace '^Required-by:\s*', '').Trim() }

        if ($requiredBy) {
          $status = 'SKIPPED_REQUIRED_BY'
        }
        else {
          & $python -m pip install $Requirement 2>&1 | Out-Null
          if ($LASTEXITCODE -ne 0) {
            $status = 'FAILED'
          }
          else {
            & $python -m pip uninstall -y orjson 2>&1 | Out-Null
            $status = if ($LASTEXITCODE -eq 0) { 'REMEDIATED' } else { 'FAILED' }
          }
        }
      }

      [pscustomobject]@{
        Host         = $env:COMPUTERNAME
        Version      = ($_.Name -replace '^orjson-|\.dist-info$', '')
        SitePackages = $sitePackages
        Python       = $python
        RequiredBy   = $requiredBy
        Status       = $status
      }
    }
}

if ($results) {
  $results | Export-Csv -Path $Report -NoTypeInformation -Append
}
$results
