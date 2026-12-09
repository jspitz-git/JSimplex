$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new()
$Base='\\wsl.localhost\Ubuntu\home\jspitz\JSimplex.jl\diagnostics\ft-support-pinned-four-pairs'
Add-Type -TypeDefinition (Get-Content -LiteralPath ($Base+'\reproduce\HostPin.cs') -Raw)
$parsed=@()
foreach($p in Get-ChildItem -LiteralPath ($Base+'\reproduce') -Filter '*.ps1'){$tokens=$null;$errors=$null;[void][Management.Automation.Language.Parser]::ParseInput((Get-Content -LiteralPath $p.FullName -Raw),[ref]$tokens,[ref]$errors);if($errors.Count){throw ($errors|Out-String)};$parsed+=$p.Name}
$result=@{passed=$true;etw_logfile_size=[Runtime.InteropServices.Marshal]::SizeOf([type][HostPin+LogFile]);group_affinity_size=[Runtime.InteropServices.Marshal]::SizeOf([type][HostPin+Affinity]);pdh_value_size=[Runtime.InteropServices.Marshal]::SizeOf([type][HostPin+PdhValue]);pointer_size=[IntPtr]::Size;changed_affinity=$false;started_etw=$false}
$result.parsed_PowerShell_files=$parsed
if($result.etw_logfile_size -ne 448 -or $result.group_affinity_size -ne 16 -or $result.pdh_value_size -ne 16){throw 'Unexpected Windows ABI'}
[IO.File]::WriteAllText(($Base+'\results\compile-check.json'),($result|ConvertTo-Json),[Text.UTF8Encoding]::new($false));$result|ConvertTo-Json
