param([switch]$AdminProbe)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new()
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class Cap {
 [DllImport("kernel32.dll")] public static extern IntPtr GetCurrentProcess();
 [StructLayout(LayoutKind.Sequential)] public struct LUID { public uint Low;public int High; }
 [StructLayout(LayoutKind.Sequential)] public struct TP { public uint Count;public LUID Luid;public uint Attributes; }
 [DllImport("advapi32.dll",SetLastError=true)] public static extern bool OpenProcessToken(IntPtr p,uint access,out IntPtr t);
 [DllImport("advapi32.dll",SetLastError=true,CharSet=CharSet.Unicode)] public static extern bool LookupPrivilegeValue(string machine,string name,out LUID luid);
 [DllImport("advapi32.dll",SetLastError=true)] public static extern bool AdjustTokenPrivileges(IntPtr token,bool disable,ref TP state,uint len,IntPtr prev,IntPtr needed);
 public static object EnableDebug() {
  IntPtr token;if(!OpenProcessToken(GetCurrentProcess(),0x28,out token))throw new System.ComponentModel.Win32Exception();
  try {LUID luid;if(!LookupPrivilegeValue(null,"SeDebugPrivilege",out luid))throw new System.ComponentModel.Win32Exception();
   TP tp=new TP{Count=1,Luid=luid,Attributes=2};bool ok=AdjustTokenPrivileges(token,false,ref tp,0,IntPtr.Zero,IntPtr.Zero);int e=Marshal.GetLastWin32Error();
   if(!ok || e!=0)throw new System.ComponentModel.Win32Exception(e);return new{Enabled=true,Scope="this temporary diagnostic process only"};
  }finally{CloseHandle(token);}
 }
 [DllImport("kernel32.dll",SetLastError=true)] public static extern IntPtr OpenThread(uint access,bool inherit,uint id);
 [DllImport("kernel32.dll",SetLastError=true)] public static extern IntPtr OpenProcess(uint access,bool inherit,uint id);
 [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
 [DllImport("kernel32.dll")] public static extern int GetThreadDescription(IntPtr h,out IntPtr p);
 [DllImport("kernel32.dll")] public static extern IntPtr LocalFree(IntPtr p);
 [StructLayout(LayoutKind.Sequential)] public struct GA { public UIntPtr Mask; public ushort Group,Reserved0,Reserved1,Reserved2; }
 [DllImport("kernel32.dll",SetLastError=true)] public static extern bool GetThreadGroupAffinity(IntPtr h,out GA a);
 [DllImport("kernel32.dll",SetLastError=true)] public static extern bool GetProcessAffinityMask(IntPtr h,out UIntPtr a,out UIntPtr system);
}
'@
$debug=$null
if($AdminProbe){$debug=[Cap]::EnableDebug()}
$p=Get-Process -Name vmmemWSL;$tid=$p.Threads[0].Id;$list=@()
foreach($mask in @(0x800,0xC00,0x40,0x60)) {
 $h=[Cap]::OpenThread($mask,$false,$tid);$e=[Runtime.InteropServices.Marshal]::GetLastWin32Error();$desc=$null;$group=$null;$amask=$null;$rc=$null
 if($h -ne [IntPtr]::Zero){
  try {$ptr=[IntPtr]::Zero;$rc=[Cap]::GetThreadDescription($h,[ref]$ptr);if($rc -eq 0){$desc=[Runtime.InteropServices.Marshal]::PtrToStringUni($ptr);[void][Cap]::LocalFree($ptr)}
   $ga=[Cap+GA]::new();if([Cap]::GetThreadGroupAffinity($h,[ref]$ga)){$group=$ga.Group;$amask=$ga.Mask.ToUInt64()}
  }finally{[void][Cap]::CloseHandle($h)}
 }
 $list+=[pscustomobject]@{Kind='thread';ID=$tid;Access=$mask;Opened=($h -ne [IntPtr]::Zero);Error=$e;Description=$desc;DescriptionResult=$rc;Group=$group;Affinity=$amask}
}
foreach($mask in @(0x1000,0x1200,0x2000)) {
 $h=[Cap]::OpenProcess($mask,$false,$p.Id);$e=[Runtime.InteropServices.Marshal]::GetLastWin32Error();$amask=$null
 if($h -ne [IntPtr]::Zero){try{$a=[UIntPtr]::Zero;$s=[UIntPtr]::Zero;if([Cap]::GetProcessAffinityMask($h,[ref]$a,[ref]$s)){$amask=$a.ToUInt64()}}finally{[void][Cap]::CloseHandle($h)}}
 $list+=[pscustomobject]@{Kind='process';ID=$p.Id;Access=$mask;Opened=($h -ne [IntPtr]::Zero);Error=$e;Affinity=$amask}
}
$threadDescriptions=@()
if($AdminProbe){foreach($thread in $p.Threads){$h=[Cap]::OpenThread(0x800,$false,$thread.Id);$e=[Runtime.InteropServices.Marshal]::GetLastWin32Error();$desc=$null
 if($h -ne [IntPtr]::Zero){try{$ptr=[IntPtr]::Zero;$rc=[Cap]::GetThreadDescription($h,[ref]$ptr);if($rc -eq 0){$desc=[Runtime.InteropServices.Marshal]::PtrToStringUni($ptr);[void][Cap]::LocalFree($ptr)}}finally{[void][Cap]::CloseHandle($h)}}
 $threadDescriptions+=[pscustomobject]@{ID=$thread.Id;Description=$desc;Opened=($h -ne [IntPtr]::Zero);Error=$e}
}}
$result=[pscustomobject]@{UTC=[DateTime]::UtcNow.ToString('o');IsAdministrator=([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator);DebugPrivilege=$debug;Capabilities=$list;ThreadDescriptions=$threadDescriptions;ChangedAffinity=$false}
$basename=if($AdminProbe){'capabilities-admin.json'}else{'capabilities.json'}
$output='\\wsl.localhost\Ubuntu\home\jspitz\JSimplex.jl\diagnostics\ft-support-pinned-four-pairs\results\'+$basename
[IO.File]::WriteAllText($output,($result|ConvertTo-Json -Depth 5),[Text.UTF8Encoding]::new($false))
$result|ConvertTo-Json -Depth 5
