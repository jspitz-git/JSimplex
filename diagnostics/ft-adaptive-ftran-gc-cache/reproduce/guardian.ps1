param([int]$Core=12)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new()
$Base='\\wsl.localhost\Ubuntu\home\jspitz\JSimplex.jl\diagnostics\ft-adaptive-ftran-gc-cache'
$R=$Base+'\results'
$token=[Guid]::NewGuid().ToString('N');$last=0;$pinned=$false;$failure=$null;$finished=$null
function Save($name,$value){$path=$R+'\'+$name;$tmp=$path+'.tmp';[IO.File]::WriteAllText($tmp,($value|ConvertTo-Json -Depth 10),[Text.UTF8Encoding]::new($false));if(Test-Path -LiteralPath $path){[IO.File]::Delete($path)};[IO.File]::Move($tmp,$path)}
$samples=$null
try {
 $pin=Get-Content -LiteralPath ($R+'\guardian-source-pin.json') -Raw|ConvertFrom-Json
 $source=$Base+'\reproduce\HostPin.cs'
 if((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant() -ne $pin.cs_sha256){throw 'C# guardian source pin mismatch'}
 Add-Type -TypeDefinition (Get-Content -LiteralPath $source -Raw)
 [HostPin]::EnablePrivilege('SeDebugPrivilege');[HostPin]::EnablePrivilege('SeSystemProfilePrivilege')
 $processes=@(Get-Process -Name vmmemWSL);if($processes.Count -ne 1){throw 'Expected exactly one WSL VM process'};$vm=$processes[0]
 $sets=[HostPin]::CpuSets();$selected=@($sets|Where-Object{$_.Group -eq 0 -and $_.LogicalCPU -eq $Core})
 if($selected.Count -ne 1 -or $selected[0].EfficiencyClass -ne ($sets|Measure-Object EfficiencyClass -Maximum).Maximum){throw 'Selected Windows core is not highest efficiency/performance class'}
 [HostPin]::Configure([uint32]$vm.Id,$Core,($R+'\windows-cswitch.csv'))
 [HostPin]::StartEtw();[HostPin]::StartCounters()
 $marker=[HostPin]::MarkerProof();if(!$marker.Passed){throw 'Native Windows marker/ETW physical CPU proof failed'}
 $observerMask=[Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity.ToInt64();$observerMask=$observerMask -band (-bnot ([long]1 -shl $Core));[Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity=[IntPtr]$observerMask
 Save 'guardian-ready.json' @{at=[DateTime]::UtcNow.ToString('o');token=$token;helper_pid=$PID;vm_process=$vm.Id;selected_core=$Core;cpu_sets=$sets;marker=$marker;trace=[HostPin]::Snapshot();observer_mask=$observerMask;scope='one mapped VP thread only; own observer excludes target core; no global policy/priority/VM-process-affinity changes'}
 $samples=[IO.StreamWriter]::new([IO.FileStream]::new(($R+'\windows-binding.jsonl'),[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::ReadWrite),[Text.UTF8Encoding]::new($false));$samples.AutoFlush=$true
 $lastSample=[DateTime]::MinValue;$lastWatchdog=[DateTime]::MinValue
 while(!(Test-Path -LiteralPath ($R+'\guardian.stop'))) {
  $requestPath=$R+'\request.json'
  if(Test-Path -LiteralPath $requestPath){
   $q=Get-Content -LiteralPath $requestPath -Raw|ConvertFrom-Json
   if($q.token -ne $token){throw 'Guardian request identity mismatch'}
   if([int]$q.seq -gt $last){
    if([int]$q.seq -ne $last+1){throw 'Guardian request sequence mismatch'}
    switch($q.action){
     'snapshot' {$body=@{times=[HostPin]::ThreadTimes();trace=[HostPin]::Snapshot();binding=if($pinned){[HostPin]::Binding()}else{$null}}}
     'pin' {if($pinned){throw 'No second pin'};$body=[HostPin]::Pin([uint32]$q.thread,[long]$q.creation);if(!$body.Passed){throw 'VP hard affinity readback failed'};$pinned=$true;Save 'original-binding.json' $body}
     'stop' {Save ('response-'+$q.seq+'.json') @{seq=$q.seq;token=$token;at=[DateTime]::UtcNow.ToString('o');body=@{stopping=$true}};$last=[int]$q.seq;break}
     default {throw 'Unsupported guardian action'}
    }
    if($q.action -eq 'stop'){break}
    Save ('response-'+$q.seq+'.json') @{seq=$q.seq;token=$token;at=[DateTime]::UtcNow.ToString('o');body=$body};$last=[int]$q.seq
   }
  }
  if($pinned -and ([DateTime]::UtcNow-$lastSample).TotalSeconds -ge 1){
   $binding=[HostPin]::Binding();$trace=[HostPin]::Snapshot()
   $samples.WriteLine((@{at=[DateTime]::UtcNow.ToString('o');binding=$binding;trace=$trace;counters=[HostPin]::Counters()}|ConvertTo-Json -Depth 9 -Compress))
   if(!$binding.Passed -or !$trace.ConsumerAlive -or $trace.ProcessTraceResult -ne 0 -or $trace.TargetOffCoreSwitches -ne 0 -or $trace.DecodeErrors -ne 0 -or $trace.EventsLost -ne 0 -or $trace.RealTimeBuffersLost -ne 0){throw 'Windows binding or ETW integrity lost'}
   $lastSample=[DateTime]::UtcNow
  }
  # Snapshot refreshes the decoder's rolling timestamp window. Keep it alive
  # during untimed preparation too; an idle owner must not make valid events
  # look corrupt after the initial five-minute calibration window expires.
  if(!$pinned -and ([DateTime]::UtcNow-$lastSample).TotalSeconds -ge 1){
   $trace=[HostPin]::Snapshot()
   if(!$trace.ConsumerAlive -or $trace.ProcessTraceResult -ne 0 -or $trace.DecodeErrors -ne 0 -or $trace.EventsLost -ne 0 -or $trace.RealTimeBuffersLost -ne 0){throw 'Windows prepin ETW integrity lost'}
   Save 'guardian-prepin-heartbeat.json' @{at=[DateTime]::UtcNow.ToString('o');trace=$trace}
   $lastSample=[DateTime]::UtcNow
  }
  # Never release a slow active solve: stale owner alone is insufficient.
  if($pinned -and ([DateTime]::UtcNow-$lastWatchdog).TotalSeconds -gt 60){
   $status=$R+'\status.json';$stale=$true
   if(Test-Path -LiteralPath $status){$s=Get-Content -LiteralPath $status -Raw|ConvertFrom-Json;if($s.updated){$stale=([DateTime]::UtcNow-([DateTimeOffset]::Parse($s.updated)).UtcDateTime).TotalSeconds -gt 180}}
   if($stale){$probe=Start-Process -FilePath 'wsl.exe' -ArgumentList @('-d','Ubuntu','--exec','python3','/home/jspitz/JSimplex.jl/diagnostics/ft-adaptive-ftran-gc-cache/reproduce/lock-probe.py') -Wait -PassThru -NoNewWindow;if($probe.ExitCode -eq 0){Save 'watchdog-owner-gone.json' @{at=[DateTime]::UtcNow.ToString('o');suite_lock_free=$true};break}}
   $lastWatchdog=[DateTime]::UtcNow
  }
  Start-Sleep -Milliseconds 100
 }
}catch{$failure=$_.Exception.ToString();Save 'guardian-error.json' @{at=[DateTime]::UtcNow.ToString('o');error=$failure}}
finally{
 try{if($samples){$samples.Dispose()}}catch{if(!$failure){$failure=$_.Exception.ToString()}}
 finally{
  if('HostPin' -as [type]){
   try{try{$finished=[HostPin]::Finish()}catch{if(!$failure){$failure=$_.Exception.ToString()}}}
   finally{
    $restoration=[HostPin]::Restore();$retry=0
    while(!$restoration.Passed -and $retry -lt 3){Start-Sleep -Milliseconds 100;$restoration=[HostPin]::Restore();$retry++}
    if(!$restoration.Passed){
     $failure='Affinity restoration failed; live recovery handle retained'
     Save 'guardian-restoration-needed.json' @{at=[DateTime]::UtcNow.ToString('o');restoration=$restoration;helper_pid=$PID}
     while(!$restoration.Passed){Start-Sleep -Seconds 1;if(Test-Path -LiteralPath ($R+'\restore-again')){[IO.File]::Delete($R+'\restore-again');$restoration=[HostPin]::Restore()}}
    }
    if((!$finished -or !$finished.TraceStop.Passed) -and !$failure){$failure='ETW final stop/drain/loss checks failed'}
    $finished=@{Initial=$finished;Restoration=$restoration;RestoreRetries=$retry}
   }
  }
 }
 Save 'guardian-finished.json' @{at=[DateTime]::UtcNow.ToString('o');error=$failure;result=$finished;helper_pid=$PID}
}
if($failure){exit 1}
