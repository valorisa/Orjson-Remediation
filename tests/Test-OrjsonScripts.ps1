<#
.SYNOPSIS
  Tests de non-regression des scripts de remediation orjson.
.DESCRIPTION
  - Update-OrjsonImports.ps1 : teste partout (Windows, Linux).
  - Invoke-OrjsonRemediation.ps1 : teste sous Windows uniquement, avec un vrai
    environnement virtuel Python et un acces reseau a PyPI.
  Code de sortie : 0 si tout passe, 1 sinon.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Path $PSScriptRoot -Parent
$failures = [System.Collections.Generic.List[string]]::new()

function Assert-True {
  param([bool]$Condition, [string]$Message)
  if ($Condition) {
    Write-Output "OK     $Message"
  }
  else {
    Write-Output "ECHEC  $Message"
    $failures.Add($Message)
  }
}

function Write-TestFile {
  param([string]$Path, [string]$Content)
  New-Item -ItemType Directory -Path (Split-Path -Path $Path -Parent) -Force | Out-Null
  [System.IO.File]::WriteAllText($Path, $Content, [System.Text.UTF8Encoding]::new($false))
}

$tmp = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "orjson-tests-$([guid]::NewGuid())"
New-Item -ItemType Directory -Path $tmp | Out-Null

try {
  # ---------- Update-OrjsonImports.ps1 ----------
  $src = Join-Path -Path $tmp -ChildPath 'src'
  $before = @(
    'import orjson',
    'from orjson import dumps',
    'import orjson  # note',
    '    import orjson',
    'import orjson as oj',
    'import os, orjson',
    'import orjsonx',
    'x = "e accentue : é à ü"'
  )
  $after = @(
    'import meteorjson as orjson',
    'from meteorjson import dumps',
    'import meteorjson as orjson  # note',
    '    import meteorjson as orjson',
    'import orjson as oj',
    'import os, orjson',
    'import orjsonx',
    'x = "e accentue : é à ü"'
  )
  $fileLf   = Join-Path -Path $src -ChildPath 'lf.py'
  $fileCrlf = Join-Path -Path $src -ChildPath 'crlf.py'
  $fileVenv = Join-Path -Path (Join-Path -Path $src -ChildPath '.venv') -ChildPath 'skip.py'
  $fileNone = Join-Path -Path $src -ChildPath 'none.py'
  Write-TestFile -Path $fileLf   -Content (($before -join "`n") + "`n")
  Write-TestFile -Path $fileCrlf -Content (($before -join "`r`n") + "`r`n")
  Write-TestFile -Path $fileVenv -Content "import orjson`n"
  Write-TestFile -Path $fileNone -Content "import json`n"

  $script = Join-Path -Path $repoRoot -ChildPath 'scripts/Update-OrjsonImports.ps1'

  $dry = @(& $script -Path $src)
  Assert-True ($dry.Count -eq 2) 'Simulation : 2 fichiers signales (lf.py, crlf.py)'
  Assert-True ([System.IO.File]::ReadAllText($fileLf) -eq (($before -join "`n") + "`n")) 'Simulation : aucun fichier modifie'

  $applied = @(& $script -Path $src -Apply)
  Assert-True ($applied.Count -eq 2) 'Apply : 2 fichiers modifies'
  Assert-True ([System.IO.File]::ReadAllText($fileLf) -ceq (($after -join "`n") + "`n")) 'Apply : contenu LF attendu'
  Assert-True ([System.IO.File]::ReadAllText($fileCrlf) -ceq (($after -join "`r`n") + "`r`n")) 'Apply : contenu CRLF attendu (fins de ligne conservees)'
  Assert-True ([System.IO.File]::ReadAllText($fileVenv) -ceq "import orjson`n") 'Apply : dossier .venv ignore'
  Assert-True ([System.IO.File]::ReadAllText($fileNone) -ceq "import json`n") 'Apply : fichier sans orjson inchange'
  $head = [System.IO.File]::ReadAllBytes($fileLf)[0..2]
  Assert-True (-not ($head[0] -eq 0xEF -and $head[1] -eq 0xBB -and $head[2] -eq 0xBF)) 'Apply : pas de BOM ajoute'

  # ---------- Invoke-OrjsonRemediation.ps1 (Windows) ----------
  if ($IsWindows) {
    $venv = Join-Path -Path $tmp -ChildPath 'venv'
    $venvPython = Join-Path -Path $venv -ChildPath 'Scripts\python.exe'

    & python -m venv $venv
    if ($LASTEXITCODE -ne 0) { throw 'Creation du venv impossible' }
    & $venvPython -m pip install --quiet orjson
    if ($LASTEXITCODE -ne 0) { throw 'Installation d''orjson dans le venv impossible' }

    $invoke = Join-Path -Path $repoRoot -ChildPath 'scripts/Invoke-OrjsonRemediation.ps1'

    $audit = @(& $invoke -Roots $venv -Report (Join-Path -Path $tmp -ChildPath 'audit.csv'))
    Assert-True ($audit.Count -eq 1) 'Audit : 1 installation orjson detectee'
    Assert-True ($audit[0].Status -eq 'AUDIT') 'Audit : statut AUDIT'
    Assert-True ($audit[0].Python -eq $venvPython) 'Audit : interpreteur du venv identifie'
    $stillThere = @(& $venvPython -m pip list --format=freeze) -match '^orjson=='
    Assert-True ($stillThere.Count -eq 1) 'Audit : orjson toujours installe'

    $rem = @(& $invoke -Roots $venv -Remediate -Report (Join-Path -Path $tmp -ChildPath 'rem.csv'))
    Assert-True ($rem.Count -eq 1 -and $rem[0].Status -eq 'REMEDIATED') 'Remediation : statut REMEDIATED'
    $packages = @(& $venvPython -m pip list --format=freeze)
    Assert-True (@($packages -match '^orjson==').Count -eq 0) 'Remediation : orjson desinstalle'
    Assert-True (@($packages -match '^meteorjson==').Count -eq 1) 'Remediation : meteorjson installe'
  }
  else {
    Write-Output 'IGNORE Invoke-OrjsonRemediation.ps1 : test reserve a Windows'
  }
}
finally {
  Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Write-Output "$($failures.Count) test(s) en echec."
  exit 1
}
Write-Output 'Tous les tests passent.'
