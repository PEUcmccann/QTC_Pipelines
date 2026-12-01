param(
  [string]$Src = (Join-Path $env:TEMP 'zppx'),
  [string]$OutDir = 'SAP_BW_ZPP_A01_SLICED_WORK'
)
# Builds an 11-task sliced DEV project from an export of the single-task ZPP_A01 project.
# Slices are balanced on the real row spread of ZPP_A01 (about 410k to 515k rows each): 4 plant ranges, PF69 by BOM number (3), FR90-92 (1).
$ErrorActionPreference = 'Stop'
$utf8 = New-Object Text.UTF8Encoding($false)
if (Test-Path $OutDir) { Remove-Item $OutDir -Recurse -Force }
New-Item -ItemType Directory $OutDir | Out-Null
Copy-Item (Join-Path $Src 'qtcp_project.yaml') $OutDir
$sTask = Join-Path $Src 'qtcp_tasks/SAP_BW_ZPP_A01'
$taskT = [IO.File]::ReadAllText((Join-Path $sTask 'task.yaml'))
$selT = [IO.File]::ReadAllText((Join-Path $sTask 'sourceSelection.yaml'))
$dsFile = Get-ChildItem (Join-Path $sTask 'datasets') -File | Select-Object -First 1
$dsT = [IO.File]::ReadAllText($dsFile.FullName)
$old = 'sap_bw_zpp_a01-z01x'

$PL = '\"0PLANT\"'; $BN = '\"4ZPP_A01_BOMNUMBER\"'
$filters = @(
  "$PL < '2504'",
  "$PL >= '2504' AND $PL < 'FR90'",
  "$PL >= 'FR93' AND $PL < 'PF53'",
  "$PL >= 'PF53' AND $PL <> 'PF69'",
  "$PL = 'PF69' AND $BN < '93153312'",
  "$PL = 'PF69' AND $BN >= '93153312' AND $BN < '93153784'",
  "$PL = 'PF69' AND $BN >= '93153784'",
  "$PL IN ('FR90','FR91','FR92')"
)
$vars = [ordered]@{ cloudStagingConnection = $null; platformConnection = $null; projectName = 'SAP_BW_BILLOFMATERIALS_SLICED' }
$def = [ordered]@{ variables = [ordered]@{ cloudStagingConnection = ''; platformConnection = ''; projectName = '' }; connectionProperties = [ordered]@{} }
for ($i = 1; $i -le $filters.Count; $i++) {
  $nn = '{0:D2}' -f $i
  $new = "sap_bw_zpp_a01_$nn-z${nn}x"
  $name = "SAP_BW_ZPP_A01_$nn"
  $t = Join-Path $OutDir "qtcp_tasks/$name"
  New-Item -ItemType Directory (Join-Path $t 'datasets') -Force | Out-Null
  [IO.File]::WriteAllText((Join-Path $t 'task.yaml'), $taskT.Replace($old, $new).Replace('SAP_BW_ZPP_A01', $name), $utf8)
  [IO.File]::WriteAllText((Join-Path $t 'sourceSelection.yaml'), $selT.Replace($old, $new), $utf8)
  $d = $dsT.Replace($old, $new).Replace('newTableName: ZPP_A01', "newTableName: ZPP_A01_$nn")
  $d = $d.Replace("expressionStatement: ''", "expressionStatement: `"--filter: $($filters[$i-1].Replace('"','\"').Replace('\\"','\"'))`"")
  [IO.File]::WriteAllText((Join-Path $t 'datasets' $dsFile.Name), $d, $utf8)
  $vars["task.$new.sourceConnection"] = '{{id(connection, DEV.DEV_SRC_SAP_HBP_BW)}}'
  $vars["task.$new.targetConnection"] = '{{id(connection, DEV.DEV_TGT_SNOWFLAKE_DEV_RAW)}}'
  $vars["task.$new.targetSchema"] = 'SAP'
  $vars["task.$new.targetStorageConnection"] = $null
  $vars["task.${new}:null`$_`$_SYS_BIC.schema"] = '_SYS_BIC'
  foreach ($k in 'sourceConnection', 'targetConnection', 'targetSchema', 'targetStorageConnection') { $def.variables["task.$new.$k"] = '' }
  $def.variables["task.${new}:null`$_`$_SYS_BIC.schema"] = ''
  $def.connectionProperties["task.$new.sourceConnection"] = @{ type = 'repsrc_saphana' }
  $def.connectionProperties["task.$new.targetConnection"] = @{ type = 'reptgt_qdisnowflake' }
}
[IO.File]::WriteAllText((Join-Path $OutDir 'bindings.json'), ([ordered]@{ variables = $vars } | ConvertTo-Json -Depth 5), $utf8)
[IO.File]::WriteAllText((Join-Path $OutDir 'qtcp_bindings_definition.json'), ($def | ConvertTo-Json -Depth 5), $utf8)
$vf = [ordered]@{
  nameToIdMap = [ordered]@{
    '{{id(connection, DEV.DEV_SRC_SAP_HBP_BW)}}' = '3161c0a8-f5dc-4903-b407-2d310148e6e4'
    '{{id(connection, DEV.DEV_TGT_SNOWFLAKE_DEV_RAW)}}' = '1104601e-5b0c-41d0-8a4-cf913c6039f0'
  }
  variables = $vars
}
$vf.nameToIdMap['{{id(connection, DEV.DEV_TGT_SNOWFLAKE_DEV_RAW)}}'] = '1104601e-5b0c-41d0-8a44-cf913c6039f0'
[IO.File]::WriteAllText((Join-Path $env:TEMP 'zpp-sliced-vars.json'), ($vf | ConvertTo-Json -Depth 5), $utf8)
"Built $OutDir"
