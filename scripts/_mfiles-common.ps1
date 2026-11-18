# encoding: ASCII only (no BOM). Keep this file ASCII so it parses under
# Windows PowerShell 5.1 and PowerShell 7+.
#
# Required first line for every PowerShell script that talks to M-Files COM and
# writes text back via Write-Output/stdout (workflow/state/property/user names,
# vault names, VBScript action text, etc. can all be real, non-ASCII vendor
# content -- especially in this project's bilingual French/English vaults).
#
# Default console OutputEncoding is a legacy single-byte OEM codepage (confirmed
# live: "OEM United States", CP437), which cannot represent ordinary Unicode text.
# Writing an unmappable character through it does not error -- it silently
# substitutes a WRONG byte. Confirmed live, twice: a real vendor "->" (U+2192) in
# a VBScript comment became an invalid raw 0x1A control byte (which downstream
# JSON.parse correctly rejected); "Controle"/"Credit"/"Decoupe" in real Conformity
# state/transition names became "Contr?le"/"Cr?dit" (mojibake, silently wrong,
# no error at all). The underlying M-Files data was never corrupt in either case
# -- this is purely a console output-encoding bug, and it reproduces on ANY
# non-ASCII character, not just the ones caught so far.
#
# Dot-source this file as the FIRST line of any new M-Files-COM script:
#   . "$PSScriptRoot\_mfiles-common.ps1"
# See skills.md's matching entry for the full incident history.
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'lib\user-association.ps1')

# Historical entry marker candidate; unverified until an approved live spike.
$EntryTransitionNoStateIdUnverified = 0

function Normalize-BridgeName([AllowNull()][string]$Value) {
    if ($null -eq $Value) { return '' }
    return $Value.Trim().Normalize([Text.NormalizationForm]::FormC)
}

function Get-BridgeNameKey([AllowNull()][string]$Value) {
    return (Normalize-BridgeName $Value).ToUpperInvariant()
}

function Test-BridgeNameEqual([AllowNull()][string]$Left, [AllowNull()][string]$Right, [switch]$IgnoreCase) {
    $comparison = if ($IgnoreCase) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    return [string]::Equals((Normalize-BridgeName $Left), (Normalize-BridgeName $Right), $comparison)
}

function Normalize-BridgeBlueprintNames($Blueprint) {
    foreach ($kind in @('valueLists', 'objectTypes', 'propertyDefs', 'workflows', 'classes')) {
        foreach ($entry in @($Blueprint[$kind])) {
            if ($entry -isnot [System.Collections.IDictionary]) { continue }
            if ($entry.Contains('name')) { $entry['name'] = Normalize-BridgeName ([string]$entry['name']) }
            if ($entry.Contains('alias')) { $entry['alias'] = Normalize-BridgeName ([string]$entry['alias']) }
            switch ($kind) {
                'valueLists' {
                    foreach ($value in @($entry.values)) {
                        if ($value -is [System.Collections.IDictionary] -and $value.Contains('name')) {
                            $value['name'] = Normalize-BridgeName ([string]$value['name'])
                        }
                    }
                }
                'objectTypes' {
                    if ($entry.Contains('plural')) { $entry['plural'] = Normalize-BridgeName ([string]$entry['plural']) }
                    if ($entry.Contains('implicitClassProperties') -and $entry['implicitClassProperties'] -is [array]) {
                        foreach ($property in $entry['implicitClassProperties']) {
                            if ($property -is [System.Collections.IDictionary] -and $property.Contains('name')) {
                                $property['name'] = Normalize-BridgeName ([string]$property['name'])
                            }
                        }
                    }
                }
                'propertyDefs' {
                    if ($entry.Contains('lookupTarget') -and $entry.lookupTarget -is [System.Collections.IDictionary]) {
                        $entry.lookupTarget['name'] = Normalize-BridgeName ([string]$entry.lookupTarget['name'])
                    }
                }
                'workflows' {
                    foreach ($child in @($entry.states) + @($entry.transitions)) {
                        if ($child -is [System.Collections.IDictionary] -and $child.Contains('name')) {
                            $child['name'] = Normalize-BridgeName ([string]$child['name'])
                        }
                    }
                }
                'classes' {
                    if ($entry.Contains('objectType')) { $entry['objectType'] = Normalize-BridgeName ([string]$entry['objectType']) }
                    if ($entry.Contains('workflow') -and $null -ne $entry['workflow']) {
                        $entry['workflow'] = Normalize-BridgeName ([string]$entry['workflow'])
                    }
                    foreach ($property in @($entry.properties)) {
                        if ($property -is [System.Collections.IDictionary] -and $property.Contains('name')) {
                            $property['name'] = Normalize-BridgeName ([string]$property['name'])
                        }
                    }
                }
            }
        }
    }
    return $Blueprint
}
