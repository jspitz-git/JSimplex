$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new()
$base='\\wsl.localhost\Ubuntu\home\jspitz\JSimplex.jl\diagnostics\ft-support-pinned-four-pairs'
$path=$base+'\reproduce\capabilities.ps1'
$pin=Get-Content -LiteralPath ($base+'\results\capability-helper-pin.json') -Raw|ConvertFrom-Json
$actual=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
if($actual -ne $pin.sha256){throw 'Capability helper hash mismatch; no elevation'}
$text=Get-Content -LiteralPath $path -Raw
$code="& {`n"+$text+"`n} -AdminProbe"
$encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))
$record=$base+'\results\admin-capabilities-launch.json'
if(Test-Path -LiteralPath $record){throw 'Existing UAC launch marker; no automatic repeated launch'}
[IO.File]::WriteAllText($record,(@{at=[DateTime]::UtcNow.ToString('o');sha256=$actual;read_only=$true;via='standard Windows RunAs UAC';changed_affinity=$false}|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
try{
 $child=Start-Process -FilePath ($PSHOME+'\powershell.exe') -Verb RunAs -ArgumentList @('-NoProfile','-NonInteractive','-EncodedCommand',$encoded) -Wait -PassThru
 $result=@{exit=$child.ExitCode;at=[DateTime]::UtcNow.ToString('o');sha256=$actual}
}catch{$result=@{error=$_.Exception.Message;at=[DateTime]::UtcNow.ToString('o');sha256=$actual}}
[IO.File]::WriteAllText(($base+'\results\admin-capabilities-result.json'),($result|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
$result|ConvertTo-Json
