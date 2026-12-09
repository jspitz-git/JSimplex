param([string]$Output, [string]$StopFile, [switch]$Once)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new()
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class ReadHost {
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetSystemCpuSetInformation(IntPtr p,uint len,out uint needed,IntPtr process,uint flags);
 [DllImport("kernel32.dll")] public static extern bool GetSystemPowerStatus(out PowerStatus p);
 [StructLayout(LayoutKind.Sequential)] public struct PowerStatus { public byte ACLineStatus, BatteryFlag, BatteryLifePercent, SystemStatusFlag; public uint BatteryLifeTime,BatteryFullLifeTime; }
 [DllImport("powrprof.dll")] public static extern uint PowerGetActiveScheme(IntPtr root,out IntPtr p);
 [DllImport("kernel32.dll")] public static extern IntPtr LocalFree(IntPtr p);
 public static object CpuSets() {
  uint n;GetSystemCpuSetInformation(IntPtr.Zero,0,out n,IntPtr.Zero,0);IntPtr b=Marshal.AllocHGlobal((int)n);
  try {if(!GetSystemCpuSetInformation(b,n,out n,IntPtr.Zero,0))throw new System.ComponentModel.Win32Exception();
   var rows=new System.Collections.Generic.List<object>();int off=0;
   while(off<n){IntPtr p=IntPtr.Add(b,off);int size=Marshal.ReadInt32(p);if(size<32)throw new Exception("short CPU set");
    rows.Add(new {Size=size,Type=Marshal.ReadInt32(p,4),Id=Marshal.ReadInt32(p,8),Group=Marshal.ReadInt16(p,12),LogicalCPU=Marshal.ReadByte(p,14),Core=Marshal.ReadByte(p,15),Cache=Marshal.ReadByte(p,16),NUMA=Marshal.ReadByte(p,17),EfficiencyClass=Marshal.ReadByte(p,18),Flags=Marshal.ReadByte(p,19),SchedulingClass=Marshal.ReadByte(p,20)});off+=size;}
   return rows;
  }finally{Marshal.FreeHGlobal(b);}
 }
 public static object Power(){PowerStatus ps;bool ok=GetSystemPowerStatus(out ps);IntPtr p;uint rc=PowerGetActiveScheme(IntPtr.Zero,out p);string g=null;if(rc==0){g=Marshal.PtrToStructure<Guid>(p).ToString();LocalFree(p);}return new {PowerStatusAvailable=ok,AC=ps.ACLineStatus,BatteryPercent=ps.BatteryLifePercent,BatterySaver=ps.SystemStatusFlag,SchemeResult=rc,Scheme=g};}
}
'@
function Safely($script) { try { & $script } catch { @{unavailable=$_.Exception.Message} } }
function Sample {
 $at=[DateTime]::UtcNow.ToString('o');$sw=[Diagnostics.Stopwatch]::StartNew()
 $cpu=Safely { @(Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation | Select-Object Name,PercentProcessorTime,PercentProcessorUtility,PercentProcessorPerformance,ProcessorFrequency,PercentofMaximumFrequency,ParkingStatus) }
 $procs=Safely { @(Get-CimInstance Win32_PerfFormattedData_PerfProc_Process | Where-Object {$_.Name -notmatch '^(_Total|Idle)$' -and ($_.PercentProcessorTime -gt 0 -or $_.Name -match 'vmmem|wsl|powershell|MsMpEng|ekrn|ChatGPT|Codex')} | Sort-Object PercentProcessorTime -Descending | Select-Object -First 30 Name,IDProcess,PercentProcessorTime,WorkingSetPrivate,IODataBytesPersec,PageFaultsPersec) }
 $mem=Safely { Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory | Select-Object AvailableMBytes,PagesInputPersec,PageReadsPersec,PagesOutputPersec,CommittedBytes,CommitLimit }
 $system=Safely { Get-CimInstance Win32_PerfFormattedData_PerfOS_System | Select-Object ProcessorQueueLength,ContextSwitchesPersec,SystemCallsPersec }
 $power=Safely { [ReadHost]::Power() }
 $sw.Stop()
 @{kind='sample';at=$at;end=[DateTime]::UtcNow.ToString('o');collection_ms=$sw.Elapsed.TotalMilliseconds;cpu=$cpu;processes=$procs;memory=$mem;system=$system;power=$power}
}
$meta=@{kind='metadata';at=[DateTime]::UtcNow.ToString('o');cpu_sets=(Safely {[ReadHost]::CpuSets()});power=(Safely {[ReadHost]::Power()});processor=(Safely {Get-CimInstance Win32_Processor | Select-Object Name,NumberOfCores,NumberOfLogicalProcessors,CurrentClockSpeed,MaxClockSpeed});note='Read-only; frequency/performance counters are reported telemetry, not independently calibrated clocks. CIM monitor overhead is included and not subtracted.'}
if($Once){$meta|ConvertTo-Json -Depth 8; Sample|ConvertTo-Json -Depth 8;exit}
$stream=[IO.FileStream]::new($Output,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::ReadWrite)
$writer=[IO.StreamWriter]::new($stream,[Text.UTF8Encoding]::new($false));$writer.AutoFlush=$true
try {
 $writer.WriteLine(($meta|ConvertTo-Json -Depth 8 -Compress))
 while(!(Test-Path -LiteralPath $StopFile)) {
  $writer.WriteLine(((Sample)|ConvertTo-Json -Depth 8 -Compress))
  Start-Sleep -Milliseconds 2000
 }
}finally{$writer.Dispose()}
