<#
.SYNOPSIS
  Réécrit les imports orjson en meteorjson dans les fichiers .py d'un dossier.
.DESCRIPTION
  Simulation par défaut : liste les fichiers qui seraient modifiés. Utiliser -Apply pour écrire.
  Formes traitées : "import orjson" et "from orjson import ...".
  Les imports avec alias ou multiples restent à corriger à la main.
.NOTES
  Non testé sur un parc réel. Relire le diff et lancer les tests après application.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Path,
  [switch]$Apply
)

$excluded = '[\\/](\.git|\.venv|venv|node_modules|site-packages)[\\/]'
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

Get-ChildItem -Path $Path -Recurse -File -Filter '*.py' |
  Where-Object { $_.FullName -notmatch $excluded } |
  ForEach-Object {
    $original = [System.IO.File]::ReadAllText($_.FullName)

    $updated = $original `
      -replace '(?m)^([ \t]*)import[ \t]+orjson(?=[ \t]*(?:#.*)?\r?$)', '$1import meteorjson as orjson' `
      -replace '(?m)^([ \t]*)from[ \t]+orjson[ \t]+import\b', '$1from meteorjson import'

    if ($updated -ne $original) {
      if ($Apply) {
        [System.IO.File]::WriteAllText($_.FullName, $updated, $utf8NoBom)
        "MODIFIÉ  $($_.FullName)"
      }
      else {
        "À MODIFIER  $($_.FullName)"
      }
    }
  }
