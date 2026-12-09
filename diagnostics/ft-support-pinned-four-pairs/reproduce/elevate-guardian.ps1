$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new()
$Base='\\wsl.localhost\Ubuntu\home\jspitz\JSimplex.jl\diagnostics\ft-support-pinned-four-pairs';$R=$Base+'\results'
$pin=Get-Content -LiteralPath ($R+'\guardian-source-pin.json') -Raw|ConvertFrom-Json
foreach($pair in @(@('guardian.ps1','ps_sha256'),@('HostPin.cs','cs_sha256'),@('lock-probe.py','probe_sha256'))){$actual=(Get-FileHash -LiteralPath ($Base+'\reproduce\'+$pair[0]) -Algorithm SHA256).Hash.ToLowerInvariant();if($actual -ne $pin.($pair[1])){throw ('Guardian source pin mismatch: '+$pair[0])}}
$record=$R+'\guardian-launch.json';if(Test-Path -LiteralPath $record){throw 'Existing guardian launch marker; no duplicate'}
$text=Get-Content -LiteralPath ($Base+'\reproduce\guardian.ps1') -Raw
$code="& {`n"+$text+"`n} -Core 12";$encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))
[IO.File]::WriteAllText($record,(@{at=[DateTime]::UtcNow.ToString('o');source_pin=$pin;core=12;scope='temporary one mapped WSL VP thread; exact restore; ETW physical proof';via='standard UAC'}|ConvertTo-Json -Depth 5),[Text.UTF8Encoding]::new($false))
try{$child=Start-Process -FilePath ($PSHOME+'\powershell.exe') -Verb RunAs -ArgumentList @('-NoProfile','-NonInteractive','-EncodedCommand',$encoded) -Wait -PassThru;$result=@{exit=$child.ExitCode;at=[DateTime]::UtcNow.ToString('o')}}
catch{$result=@{error=$_.Exception.Message;at=[DateTime]::UtcNow.ToString('o')}}
[IO.File]::WriteAllText(($R+'\guardian-launch-result.json'),($result|ConvertTo-Json),[Text.UTF8Encoding]::new($false));$result|ConvertTo-Json
