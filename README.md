# orjson-remediation

Scripts PowerShell pour **inventorier** les installations de la bibliothèque Python `orjson` sur un parc Windows 11 Enterprise, puis **migrer** vers `meteorjson` (fork temporaire de Trail of Bits).

> **État au 11 décembre 2026** : aucune version corrigée d'`orjson` n'existe. Rétrograder vers une version plus ancienne n'est pas une solution (voir [Failles concernées](#failles-concernées)).

> **Avertissement** : ces scripts sont testés par le CI sous Windows (PowerShell 7, environnement virtuel Python réel). Ils n'ont pas été exécutés sur un parc réel ni sous Windows PowerShell 5.1. Valide-les sur une machine pilote, en mode audit, avant toute remédiation.

## Contexte

Le 10 décembre 2026, Trail of Bits et OpenAI ont publié cinq vulnérabilités non corrigées dans `orjson`. Elles ont été signalées au mainteneur à partir du 6 août 2026, sans correctif publié depuis. Les failles permettent, selon les cas, un plantage, une fuite de données d'une requête à l'autre, la lecture erronée d'un JSON (par exemple un JWT) ou, avec une disposition favorable du tas, l'exécution de code.

Pour les cinq failles, la source est la bibliothèque elle-même : il n'y a pas cinq correctifs à appliquer, mais une migration à conduire.

## Failles concernées

| Faille | Identifiant | Versions affectées (publiées) |
|---|---|---|
| Substitution de clés à l'analyse (cache de clés à hachage faible) | CVE-2026-111182 | 2.0.10 à 3.13.0 |
| Dépassement de tampon, tableaux imbriqués (sérialiseur) | CVE-2026-120505 / CVE-2026-120506 (*) | 3.10.6 à 3.13.0, et certaines 3.8.x selon la plateforme |
| Dépassement de tampon, tableaux NumPy `float64` (sérialiseur) | CVE-2026-120505 / CVE-2026-120506 (*) | aucune plage publiée |
| Dépassement de tampon, tableaux mêlant chaînes et nombres | CVE-2026-111186 | 3.12.0 et 3.13.0 |
| Lecture après libération (`memoryview` passé à `orjson.loads()`) | CVE-2026-111189 | 3.5.0 à 3.13.0 |

(*) La note CERT/CC VU#691395 et les enregistrements CVE publiés ne s'accordent pas sur l'attribution des deux identifiants `CVE-2026-1205xx` aux deux failles de sérialisation. Vérifie les enregistrements avant de citer un identifiant dans un rapport.

Les chercheurs indiquent que des versions plus anciennes peuvent aussi être touchées.

## Contenu du dépôt

| Fichier | Rôle |
|---|---|
| `scripts/Invoke-OrjsonRemediation.ps1` | Audit des environnements Python contenant `orjson`, puis remplacement par `meteorjson` avec `-Remediate`. |
| `scripts/Update-OrjsonImports.ps1` | Réécriture des imports `orjson` dans le code source (simulation par défaut). |

## Prérequis

- Windows 11 Enterprise, PowerShell 7 (`pwsh`).
- Droits administrateur pour les installations Python globales ; les environnements virtuels d'un utilisateur se traitent avec son compte.
- `pip` fonctionnel dans chaque interpréteur traité.

## Utilisation

### 1. Audit (aucune modification)

```powershell
pwsh -File .\scripts\Invoke-OrjsonRemediation.ps1
```

Le script parcourt les racines par défaut (`C:\Users`, `C:\Program Files`, `C:\ProgramData`), repère les dossiers `orjson-*.dist-info` et écrit un rapport CSV dans `%ProgramData%\orjson-audit.csv`. Pour cibler d'autres racines :

```powershell
pwsh -File .\scripts\Invoke-OrjsonRemediation.ps1 -Roots 'D:\', 'C:\Projets'
```

### 2. Remédiation

```powershell
pwsh -File .\scripts\Invoke-OrjsonRemediation.ps1 -Remediate
```

Pour chaque environnement trouvé, le script :

1. consulte le champ `Required-by` de `pip show orjson` ;
2. installe `meteorjson` ;
3. désinstalle `orjson`, **sauf** si un paquet en dépend encore (statut `SKIPPED_REQUIRED_BY`).

Statuts possibles dans le rapport : `AUDIT`, `REMEDIATED`, `SKIPPED_REQUIRED_BY`, `NO_INTERPRETER`, `FAILED`.

Au 11 décembre 2026, la seule version publiée de `meteorjson` constatée avec `pip index versions meteorjson` est la 3.13.0. Pour épingler une version de `meteorjson`, vérifie d'abord les versions disponibles sur [PyPI](https://pypi.org/project/meteorjson), puis :

```powershell
pwsh -File .\scripts\Invoke-OrjsonRemediation.ps1 -Remediate -Requirement 'meteorjson==X.Y.Z'
```

### 3. Code source

Simulation (liste les fichiers qui seraient modifiés) :

```powershell
pwsh -File .\scripts\Update-OrjsonImports.ps1 -Path C:\src
```

Application :

```powershell
pwsh -File .\scripts\Update-OrjsonImports.ps1 -Path C:\src -Apply
```

Seules deux formes sont réécrites :

| Avant | Après |
|---|---|
| `import orjson` | `import meteorjson as orjson` |
| `from orjson import ...` | `from meteorjson import ...` |

Les imports avec alias ou multiples (`import orjson as oj`, `import os, orjson`) sont à corriger à la main. Dans les fichiers de dépendances, remplace `orjson` par `meteorjson` (avec `uv` : `exclude-dependencies = ["orjson"]` sous `[tool.uv]` dans `pyproject.toml`, puis resynchroniser).

Relis le diff (`git diff`) et lance ta suite de tests : un remplacement textuel peut toucher des chaînes multilignes.

## Limites

- **Dépendances transitives** : si un paquet tiers importe `orjson`, le script ne désinstalle pas `orjson`. Le shim `meteorjson[orjson]` redirige les imports, mais il peut échouer si `orjson` est chargé avant lui, et il ne supprime pas le paquet d'origine.
- **Binaires et conteneurs** : les exécutables PyInstaller et les images de conteneur embarquent leur propre copie d'`orjson`. Il faut les reconstruire ; ces scripts ne les couvrent pas.
- **Environnements sans interpréteur détecté** (installations par utilisateur, par exemple) : le script les signale `NO_INTERPRETER` sans les modifier.
- **Comportement** : les types de retour et certains comportements diffèrent entre bibliothèques JSON. Teste avant de déployer.

## Déploiement à l'échelle

- **Intune** : script de remédiation avec détection en mode audit, puis passage en `-Remediate` par vagues.
- **SCCM/MECM** ou `Invoke-Command` : collecter les CSV dans un partage central pour suivre l'avancement.

## Migration à long terme

`meteorjson` est une solution transitoire : Trail of Bits ne promet des correctifs que jusqu'au **31 mai 2027**. Les chercheurs recommandent de confier le traitement des données non fiables au module standard `json` ou à `pydantic_core` lorsque c'est possible.

Mesures intermédiaires (CERT/CC) contre les failles du sérialiseur : valider les données passées à `orjson.dumps()`, limiter la profondeur d'imbrication à moins de 200 niveaux, contrôler les tableaux NumPy avant sérialisation, exécuter `orjson` avec le minimum de privilèges dans un bac à sable. Aucune mesure intermédiaire n'est indiquée contre la faille d'analyse, hormis le changement de bibliothèque.

## Projets concernés

Au 11 décembre 2026, Home Assistant a publié des versions qui remplacent `orjson` par `meteorjson` :

| Projet | Version | Source |
|---|---|---|
| Home Assistant Core | 2026.12.2 | Annonce officielle de Home Assistant (11 décembre 2026) |
| Home Assistant Supervisor | 2026.12.2 (installé avec le Core sous Home Assistant OS) | Même annonce |

Nabu Casa a désactivé l'accès distant via Home Assistant Link pour les installations en 2026.12.1 ou antérieures, jusqu'à la mise à jour. D'autres projets de l'écosystème ont publié des correctifs (Music Assistant 2.10.16, d'après la presse spécialisée) : vérifie auprès de chaque projet, cette liste n'est pas exhaustive.

## Références

- Trail of Bits, [Unpatched critical vulnerabilities in orjson](https://blog.trailofbits.com/2026/12/10/unpatched-critical-vulnerabilities-in-orjson/) (10 décembre 2026)
- CERT/CC, [VU#691395](https://kb.cert.org/vuls/id/691395)
- Home Assistant, [Critical security update in Home Assistant 2026.12.2](https://www.home-assistant.io/blog/2026/12/11/critical-security-update-in-home-assistant-2026-12-2/) et [alerte orjson](https://alerts.home-assistant.io/alerts/orjson/)
- The Hacker News, [Python Library With 238 Million Monthly Downloads Has Unpatched Code Execution Flaws](https://thehackernews.com/2026/12/python-library-with-238-million-monthly.html)
- [`meteorjson` sur GitHub](https://github.com/trailofbits/meteorjson/) et [sur PyPI](https://pypi.org/project/meteorjson)

## Licence

Distribué sous licence MIT. Voir le fichier [LICENSE](LICENSE).
