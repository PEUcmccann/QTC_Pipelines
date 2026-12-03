param(
  [string]$Src = 'SAP_BW_BILLOFMATERIALS_SLICED_2026-11-20T10_23_17.420Z_ALL',
  [string]$Dst = 'SAP_BW_ZPP_A01_WORK'
)
# Builds a one-task DEV project folder that lands _SYS_BIC."system-local.bw.bw2hana/ZPP_A01" into DEV_RAW.SAP.ZPP_A01.
$ErrorActionPreference = 'Stop'
$utf8 = New-Object Text.UTF8Encoding($false)
if (Test-Path $Dst) { Remove-Item $Dst -Recurse -Force }
$t = Join-Path $Dst 'qtcp_tasks/SAP_BW_ZPP_A01'
New-Item -ItemType Directory (Join-Path $t 'datasets') -Force | Out-Null
Copy-Item (Join-Path $Src 'qtcp_project.yaml') $Dst
$old = 'sap_bw_billofmaterials_01-b01x'
$new = 'sap_bw_zpp_a01-z01x'
$s = Join-Path $Src 'qtcp_tasks/SAP_BW_BILLOFMATERIALS_01'

$task = [IO.File]::ReadAllText((Join-Path $s 'task.yaml')).Replace($old, $new).Replace('SAP_BW_BILLOFMATERIALS_01', 'SAP_BW_ZPP_A01')
[IO.File]::WriteAllText((Join-Path $t 'task.yaml'), $task, $utf8)

$sel = @"
sourceConnection: '{{task.$new.sourceConnection}}'
includePatterns: []
excludePatterns: []
explicitlySelected:
  - name: system-local.bw.bw2hana/ZPP_A01
    schema: '{{task.${new}:null`$_`$_SYS_BIC.schema}}'
    type: VIEW
"@
[IO.File]::WriteAllText((Join-Path $t 'sourceSelection.yaml'), $sel + "`n", $utf8)

$ds = @"
properties:
  id: system-local`$2E`$bw`$2E`$bw2hana`$2F`$zpp_a01
  name: system-local.bw.bw2hana`$_`$ZPP_A01
  type: LANDING
  inputDatasets:
    - type: VIEW
      name: system-local.bw.bw2hana/ZPP_A01
      projectId: '{{ref(project.current.projectId)}}'
      taskId: $new
      schema: '{{task.${new}:null`$_`$_SYS_BIC.schema}}'
  virtualDataset: false
  description: ''
transformations:
  newTableName: ZPP_A01
  filter:
    expressionStatement: ''
    alias: []
  columnTransformations: []
sourceTable:
  schema: '{{task.${new}:null`$_`$_SYS_BIC.schema}}'
  type: VIEW
  name: system-local.bw.bw2hana/ZPP_A01
  tableDef:
    columns: []
    secureQri: ''
    fullLoadOnly: false
"@
[IO.File]::WriteAllText((Join-Path $t 'datasets/system-local.bw.bw2hana$_$ZPP_A01.yaml'), $ds + "`n", $utf8)

$b = [IO.File]::ReadAllText((Join-Path $Src 'bindings.json')) | ConvertFrom-Json
$vars = [ordered]@{ cloudStagingConnection = $null; platformConnection = $null; projectName = 'SAP_BW_BILLOFMATERIALS_SLICED' }
$vars["task.$new.sourceConnection"] = '{{id(connection, DEV.DEV_SRC_SAP_HBP_BW)}}'
$vars["task.$new.targetConnection"] = '{{id(connection, DEV.DEV_TGT_SNOWFLAKE_DEV_RAW)}}'
$vars["task.$new.targetSchema"] = 'SAP'
$vars["task.$new.targetStorageConnection"] = $null
$vars["task.${new}:null`$_`$_SYS_BIC.schema"] = '_SYS_BIC'
$bj = [ordered]@{ variables = $vars }
[IO.File]::WriteAllText((Join-Path $Dst 'bindings.json'), ($bj | ConvertTo-Json -Depth 5), $utf8)

$def = [ordered]@{ variables = [ordered]@{ cloudStagingConnection = ''; platformConnection = ''; projectName = '' } }
$def.variables["task.$new.sourceConnection"] = ''
$def.variables["task.$new.targetConnection"] = ''
$def.variables["task.$new.targetSchema"] = ''
$def.variables["task.$new.targetStorageConnection"] = ''
$def.variables["task.${new}:null`$_`$_SYS_BIC.schema"] = ''
$def['connectionProperties'] = [ordered]@{
  "task.$new.sourceConnection" = @{ type = 'repsrc_saphana' }
  "task.$new.targetConnection" = @{ type = 'reptgt_qdisnowflake' }
}
[IO.File]::WriteAllText((Join-Path $Dst 'qtcp_bindings_definition.json'), ($def | ConvertTo-Json -Depth 5), $utf8)
"Built $Dst"
