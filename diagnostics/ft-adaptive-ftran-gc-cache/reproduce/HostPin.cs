using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

// External Windows guardian: one verified VP thread only, no solver hooks.
public static class HostPin {
 [StructLayout(LayoutKind.Sequential)] public struct Luid { public uint Low; public int High; }
 [StructLayout(LayoutKind.Sequential)] public struct Privs { public uint Count; public Luid Luid; public uint Attributes; }
 [StructLayout(LayoutKind.Sequential)] public struct Affinity { public UIntPtr Mask; public ushort Group,R0,R1,R2; }
 [StructLayout(LayoutKind.Sequential)] public struct ProcessorNumber { public ushort Group;public byte Number,Reserved; }
 [StructLayout(LayoutKind.Sequential)] public struct Filetime { public uint Low,High;public long Value { get {return ((long)High<<32)|Low;} } }
 [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)] public struct LogFile {
  [MarshalAs(UnmanagedType.LPWStr)] public string FileName;
  [MarshalAs(UnmanagedType.LPWStr)] public string LoggerName;
  public long CurrentTime; public uint BuffersRead,Mode;
  [MarshalAs(UnmanagedType.ByValArray,SizeConst=88)] public byte[] CurrentEvent;
  [MarshalAs(UnmanagedType.ByValArray,SizeConst=280)] public byte[] Header;
  public IntPtr BufferCallback;public uint BufferSize,Filled,Lost;public IntPtr RecordCallback;public uint IsKernel;public IntPtr Context;
 }
 [StructLayout(LayoutKind.Sequential)] public struct PdhValue {public uint Status;public double Value;}
 [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
 [DllImport("kernel32.dll")] static extern IntPtr GetCurrentThread();
 [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
 [DllImport("kernel32.dll")] static extern void GetCurrentProcessorNumberEx(out ProcessorNumber n);
 [DllImport("advapi32.dll",SetLastError=true)] static extern bool OpenProcessToken(IntPtr h,uint access,out IntPtr token);
 [DllImport("advapi32.dll",SetLastError=true,CharSet=CharSet.Unicode)] static extern bool LookupPrivilegeValue(string s,string n,out Luid luid);
 [DllImport("advapi32.dll",SetLastError=true)] static extern bool AdjustTokenPrivileges(IntPtr h,bool all,ref Privs p,uint size,IntPtr prev,IntPtr needed);
 [DllImport("kernel32.dll",SetLastError=true)] static extern IntPtr OpenThread(uint access,bool inherit,uint id);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool GetThreadGroupAffinity(IntPtr h,out Affinity a);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool SetThreadGroupAffinity(IntPtr h,ref Affinity a,out Affinity previous);
 [DllImport("kernel32.dll")] static extern uint GetProcessIdOfThread(IntPtr h);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool GetThreadTimes(IntPtr h,out Filetime c,out Filetime e,out Filetime k,out Filetime u);
 [DllImport("kernel32.dll")] static extern bool GetExitCodeThread(IntPtr h,out uint code);
 [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool GetSystemCpuSetInformation(IntPtr p,uint size,out uint needed,IntPtr process,uint flags);
 [DllImport("advapi32.dll",CharSet=CharSet.Unicode)] static extern uint StartTraceW(out ulong session,string name,IntPtr properties);
 [DllImport("advapi32.dll",CharSet=CharSet.Unicode)] static extern uint ControlTraceW(ulong session,string name,IntPtr properties,uint code);
 [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern ulong OpenTraceW(ref LogFile info);
 [DllImport("advapi32.dll")] static extern uint ProcessTrace([In] ulong[] handles,uint count,IntPtr start,IntPtr end);
 [DllImport("advapi32.dll")] static extern uint CloseTrace(ulong handle);
 [DllImport("pdh.dll",CharSet=CharSet.Unicode)] static extern uint PdhOpenQueryW(string source,UIntPtr user,out IntPtr q);
 [DllImport("pdh.dll",CharSet=CharSet.Unicode)] static extern uint PdhAddEnglishCounterW(IntPtr q,string path,UIntPtr user,out IntPtr c);
 [DllImport("pdh.dll")] static extern uint PdhCollectQueryData(IntPtr q);
 [DllImport("pdh.dll")] static extern uint PdhGetFormattedCounterValue(IntPtr c,uint format,out uint type,out PdhValue v);
 [DllImport("pdh.dll")] static extern uint PdhCloseQuery(IntPtr q);
 delegate void RecordDelegate(IntPtr record);
 delegate bool ConsoleHandler(uint type);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool SetConsoleCtrlHandler(ConsoleHandler handler,bool add);
 static RecordDelegate recordDelegate;
 static ConsoleHandler consoleHandler;
 static readonly object Sync=new object();
 static readonly object Lifecycle=new object();
 static HashSet<uint> candidates=new HashSet<uint>();
 static volatile HashSet<uint> candidateFilter=new HashSet<uint>();
 static Dictionary<ulong,long> switches=new Dictionary<ulong,long>();
 static long allSwitches,decodeErrors,earliest,latest,pinnedSince;static volatile uint target;static int selected;
 static long[] targetSwitches=new long[64];static long targetOffCore;
 static StreamWriter events;
 static long provider0,provider1;
 static ulong session,consumer;static IntPtr props;static string sessionName;
 static Thread consumerThread;static uint processTraceResult;static bool traceStarted;
 static IntPtr pinnedHandle;static Affinity original;static uint pinnedProcess;
 static bool pinned;
 static object lastRestoration;
 static IntPtr pdhQuery;static Dictionary<string,IntPtr> pdhCounters=new Dictionary<string,IntPtr>();
 public static void EnablePrivilege(string name) {
  IntPtr t;if(!OpenProcessToken(GetCurrentProcess(),0x28,out t))throw new Win32Exception();
  try {Luid id;if(!LookupPrivilegeValue(null,name,out id))throw new Win32Exception();Privs p=new Privs{Count=1,Luid=id,Attributes=2};bool ok=AdjustTokenPrivileges(t,false,ref p,0,IntPtr.Zero,IntPtr.Zero);int e=Marshal.GetLastWin32Error();if(!ok||e!=0)throw new Win32Exception(e);}
  finally{CloseHandle(t);}
 }
 public static object[] CpuSets() {
  uint size;GetSystemCpuSetInformation(IntPtr.Zero,0,out size,IntPtr.Zero,0);IntPtr p=Marshal.AllocHGlobal((int)size);
  try {if(!GetSystemCpuSetInformation(p,size,out size,IntPtr.Zero,0))throw new Win32Exception();var rows=new List<object>();
   for(int off=0;off<size;){IntPtr q=IntPtr.Add(p,off);int n=Marshal.ReadInt32(q);if(n<32)throw new Exception("invalid CPU-set size");
    rows.Add(new{Id=Marshal.ReadInt32(q,8),Group=Marshal.ReadInt16(q,12),LogicalCPU=Marshal.ReadByte(q,14),Core=Marshal.ReadByte(q,15),Cache=Marshal.ReadByte(q,16),EfficiencyClass=Marshal.ReadByte(q,18),SchedulingClass=Marshal.ReadByte(q,20)});off+=n;}
   return rows.ToArray();
  }finally{Marshal.FreeHGlobal(p);}
 }
 public static void Configure(uint process,int physicalCpu,string output) {
  if(IntPtr.Size!=8 || Marshal.SizeOf(typeof(LogFile))!=448)throw new Exception("unsupported ETW ABI");
  selected=physicalCpu;pinnedProcess=process;
  foreach(ProcessThread t in Process.GetProcessById((int)process).Threads)candidates.Add((uint)t.Id);
  candidateFilter=new HashSet<uint>(candidates);
  events=new StreamWriter(new FileStream(output,FileMode.CreateNew,FileAccess.Write,FileShare.ReadWrite),new UTF8Encoding(false));events.WriteLine("filetime_utc,cpu,new_thread,old_thread,target");events.Flush();
  string emergency=Path.Combine(Path.GetDirectoryName(output),"emergency-restoration.txt");
  consoleHandler=delegate(uint kind){try{object restored=Restore();if(traceStarted&&props!=IntPtr.Zero)ControlTraceW(session,sessionName,props,1);File.AppendAllText(emergency,DateTime.UtcNow.ToString("o")+" signal="+kind+" "+restored+Environment.NewLine);}catch(Exception e){try{File.AppendAllText(emergency,e.ToString());}catch{}}return false;};
  if(!SetConsoleCtrlHandler(consoleHandler,true))throw new Win32Exception();
  byte[] guid=new Guid("3d6fa8d1-fe05-11d0-9dda-00c04fd7ba7c").ToByteArray();provider0=BitConverter.ToInt64(guid,0);provider1=BitConverter.ToInt64(guid,8);
 }
 static void Record(IntPtr p) {
  try {
   if(Marshal.ReadByte(p,45)!=36 || Marshal.ReadInt64(p,24)!=provider0 || Marshal.ReadInt64(p,32)!=provider1)return;
   if((ushort)Marshal.ReadInt16(p,86)<8){Interlocked.Increment(ref decodeErrors);return;}
   Interlocked.Increment(ref allSwitches);
   IntPtr data=Marshal.ReadIntPtr(p,96);uint next=(uint)Marshal.ReadInt32(data),prev=(uint)Marshal.ReadInt32(data,4);uint t=target;
   if(t==0 ? !candidateFilter.Contains(next) : (next!=t && prev!=t))return;
   ushort flags=(ushort)Marshal.ReadInt16(p,4);int cpu=(flags&0x0200)!=0?(ushort)Marshal.ReadInt16(p,80):Marshal.ReadByte(p,80);long at=Marshal.ReadInt64(p,16);
   if(cpu>=64 || at<Interlocked.Read(ref earliest) || at>Interlocked.Read(ref latest)){Interlocked.Increment(ref decodeErrors);return;}
   lock(Sync){
    if(t==0){ulong key=((ulong)next<<16)|(uint)cpu;long n;switches.TryGetValue(key,out n);switches[key]=n+1;}
    else if(at>=Interlocked.Read(ref pinnedSince)){if(next==t){targetSwitches[cpu]++;if(cpu!=selected)targetOffCore++;}events.WriteLine(at+","+cpu+","+next+","+prev+","+t);}
   }
  }catch{Interlocked.Increment(ref decodeErrors);}
 }
 public static void StartEtw() {
  sessionName="JSimplexPinned-"+Guid.NewGuid().ToString("N");int bytes=120+(sessionName.Length+1)*2;
  earliest=DateTime.UtcNow.AddMinutes(-1).ToFileTimeUtc();latest=DateTime.UtcNow.AddMinutes(5).ToFileTimeUtc();
  props=Marshal.AllocHGlobal(bytes);Marshal.Copy(new byte[bytes],0,props,bytes);
  // Named system loggers require their OWN GUID, not reserved NT Kernel Logger GUID.
  Marshal.WriteInt32(props,0,bytes);Marshal.Copy(Guid.NewGuid().ToByteArray(),0,IntPtr.Add(props,24),16);
  Marshal.WriteInt32(props,40,1);Marshal.WriteInt32(props,44,0x20000);Marshal.WriteInt32(props,48,64);Marshal.WriteInt32(props,52,8);Marshal.WriteInt32(props,56,128);
  Marshal.WriteInt32(props,64,0x02000100);Marshal.WriteInt32(props,68,1);Marshal.WriteInt32(props,72,0x13);Marshal.WriteInt32(props,116,120);
  Marshal.Copy(Encoding.Unicode.GetBytes(sessionName+"\0"),0,IntPtr.Add(props,120),(sessionName.Length+1)*2);
  uint rc=StartTraceW(out session,sessionName,props);if(rc!=0)throw new Win32Exception((int)rc);traceStarted=true;
  recordDelegate=Record;LogFile info=new LogFile{LoggerName=sessionName,Mode=0x10000100,CurrentEvent=new byte[88],Header=new byte[280],RecordCallback=Marshal.GetFunctionPointerForDelegate(recordDelegate)};
  consumer=OpenTraceW(ref info);if(consumer==ulong.MaxValue)throw new Win32Exception(Marshal.GetLastWin32Error());
  consumerThread=new Thread(delegate(){processTraceResult=ProcessTrace(new[]{consumer},1,IntPtr.Zero,IntPtr.Zero);});consumerThread.IsBackground=true;consumerThread.Start();
 }
 public static object Snapshot() {
  Interlocked.Exchange(ref latest,DateTime.UtcNow.AddMinutes(5).ToFileTimeUtc());
  lock(Sync){events.Flush();var counts=new List<object>();if(target==0){foreach(var p in switches)counts.Add(new{Thread=(uint)(p.Key>>16),Cpu=(int)(p.Key&65535),Switches=p.Value});}
   else {for(int cpu=0;cpu<64;cpu++)if(targetSwitches[cpu]!=0)counts.Add(new{Thread=target,Cpu=cpu,Switches=targetSwitches[cpu]});}
   uint rc=ControlTraceW(session,sessionName,props,0);if(rc!=0)throw new Win32Exception((int)rc);
   return new{At=DateTime.UtcNow.ToString("o"),Session=sessionName,AllSwitches=Interlocked.Read(ref allSwitches),DecodeErrors=decodeErrors,EventsLost=Marshal.ReadInt32(props,88),RealTimeBuffersLost=Marshal.ReadInt32(props,100),ThreadCpuSwitches=counts.ToArray(),Target=target,TargetOffCoreSwitches=targetOffCore,ConsumerAlive=consumerThread!=null&&consumerThread.IsAlive,ProcessTraceResult=processTraceResult};
  }
 }
 public static object[] ThreadTimes() {
  var rows=new List<object>();foreach(uint id in candidates){IntPtr h=OpenThread(0x800,false,id);if(h==IntPtr.Zero)continue;
   try {Filetime c,e,k,u;if(GetThreadTimes(h,out c,out e,out k,out u))rows.Add(new{Thread=id,Creation=c.Value,Kernel100ns=k.Value,User100ns=u.Value});}
   finally{CloseHandle(h);}}
  return rows.ToArray();
 }
 public static object MarkerProof() {
  var result=new Dictionary<string,object>();uint id=0;Affinity previous=new Affinity();Exception fail=null;
  Thread t=new Thread(delegate(){bool changed=false;
   try{id=GetCurrentThreadId();lock(Sync){candidates.Add(id);candidateFilter=new HashSet<uint>(candidates);}Affinity desired=new Affinity{Mask=(UIntPtr)(1UL<<selected),Group=0};
    if(!SetThreadGroupAffinity(GetCurrentThread(),ref desired,out previous))throw new Win32Exception();changed=true;
    ProcessorNumber actual;GetCurrentProcessorNumberEx(out actual);result["ActualGroup"]=actual.Group;result["ActualCpu"]=actual.Number;result["Thread"]=id;
    for(int i=0;i<10;i++){Thread.SpinWait(500000);Thread.Sleep(10);}
   }catch(Exception e){fail=e;}finally{if(changed){Affinity ignored;SetThreadGroupAffinity(GetCurrentThread(),ref previous,out ignored);}}
  });t.Start();t.Join();if(fail!=null)throw fail;Thread.Sleep(1500);
  long seen=0,other=0;lock(Sync)foreach(var p in switches)if((uint)(p.Key>>16)==id){if((p.Key&65535)==(uint)selected)seen+=p.Value;else other+=p.Value;}
  result["EtwSelectedSwitches"]=seen;result["EtwOtherSwitches"]=other;result["Passed"]=(seen>0 && (byte)result["ActualCpu"]==selected && (ushort)result["ActualGroup"]==0);
  lock(Sync){candidates.Remove(id);candidateFilter=new HashSet<uint>(candidates);}return result;
 }
 public static object Pin(uint id,long expectedCreation) {
  lock(Lifecycle){
  if(pinned)throw new Exception("already pinned");IntPtr h=OpenThread(0x60,false,id);if(h==IntPtr.Zero)throw new Win32Exception();
  try {if(GetProcessIdOfThread(h)!=pinnedProcess)throw new Exception("VP process identity mismatch");Filetime c,e,k,u;if(!GetThreadTimes(h,out c,out e,out k,out u))throw new Win32Exception();if(c.Value!=expectedCreation)throw new Exception("VP creation identity mismatch");
   Affinity old;if(!GetThreadGroupAffinity(h,out old))throw new Win32Exception();if(old.Group!=0 || (old.Mask.ToUInt64()&(1UL<<selected))==0)throw new Exception("selected core outside original group affinity");
   Affinity desired=new Affinity{Mask=(UIntPtr)(1UL<<selected),Group=0},returned;
   // Save restoration handle/state before attempting the mutation.
   pinnedHandle=h;original=old;Interlocked.Exchange(ref pinnedSince,long.MaxValue);target=id;pinned=true;
   if(!SetThreadGroupAffinity(h,ref desired,out returned))throw new Win32Exception();
   original=returned; // API-returned immediately previous mask is authoritative.
   Interlocked.Exchange(ref pinnedSince,DateTime.UtcNow.ToFileTimeUtc());
   if(returned.Group!=old.Group || returned.Mask!=old.Mask)throw new Exception("original affinity raced");
   h=IntPtr.Zero;return Binding();
  }finally{if(h!=IntPtr.Zero && h!=pinnedHandle)CloseHandle(h);}
  }
 }
 public static object Binding() {
  lock(Lifecycle){
  if(!pinned)throw new Exception("not pinned");Affinity a;if(!GetThreadGroupAffinity(pinnedHandle,out a))throw new Win32Exception();uint code;if(!GetExitCodeThread(pinnedHandle,out code))throw new Win32Exception();
  Filetime c,e,k,u;if(!GetThreadTimes(pinnedHandle,out c,out e,out k,out u))throw new Win32Exception();
  return new{At=DateTime.UtcNow.ToString("o"),Thread=target,Process=GetProcessIdOfThread(pinnedHandle),Creation=c.Value,Group=a.Group,Mask=a.Mask.ToUInt64(),OriginalGroup=original.Group,OriginalMask=original.Mask.ToUInt64(),Alive=(code==259),Kernel100ns=k.Value,User100ns=u.Value,Passed=(a.Group==0 && a.Mask.ToUInt64()==(1UL<<selected) && code==259 && GetProcessIdOfThread(pinnedHandle)==pinnedProcess)};
  }
 }
 public static object Restore() {
  lock(Lifecycle){
  if(!pinned)return lastRestoration??new{Required=false,Passed=true};Affinity ignored;
  uint exit;if(GetExitCodeThread(pinnedHandle,out exit)&&exit!=259){CloseHandle(pinnedHandle);pinnedHandle=IntPtr.Zero;pinned=false;lastRestoration=new{Required=true,Passed=true,TargetExited=true};return lastRestoration;}
  bool ok=SetThreadGroupAffinity(pinnedHandle,ref original,out ignored);int error=ok?0:Marshal.GetLastWin32Error();Affinity after=new Affinity();bool read=GetThreadGroupAffinity(pinnedHandle,out after);
  bool exact=ok&&read&&after.Group==original.Group&&after.Mask==original.Mask;
  object report=new{Required=true,Passed=exact,Error=error,Thread=target,OriginalMask=original.Mask.ToUInt64(),AfterMask=read?after.Mask.ToUInt64():0,OriginalGroup=original.Group,AfterGroup=after.Group};
  lastRestoration=report;if(exact){CloseHandle(pinnedHandle);pinnedHandle=IntPtr.Zero;pinned=false;}return report;
  }
 }
 public static void StartCounters() {
  uint rc=PdhOpenQueryW(null,UIntPtr.Zero,out pdhQuery);if(rc!=0)return;
  foreach(var p in new[]{new[]{"Frequency","Processor Frequency"},new[]{"Performance","% Processor Performance"},new[]{"Busy","% Processor Time"}}){IntPtr c;rc=PdhAddEnglishCounterW(pdhQuery,"\\Processor Information(0,"+selected+")\\"+p[1],UIntPtr.Zero,out c);if(rc==0)pdhCounters[p[0]]=c;}
  PdhCollectQueryData(pdhQuery);
 }
 public static object Counters() {
  var data=new Dictionary<string,object>();if(pdhQuery==IntPtr.Zero)return data;uint rc=PdhCollectQueryData(pdhQuery);data["CollectionStatus"]=rc;
  foreach(var c in pdhCounters){uint type;PdhValue v;uint e=PdhGetFormattedCounterValue(c.Value,0x200,out type,out v);data[c.Key]=new{Status=e,ValueStatus=v.Status,Value=(e==0&&(v.Status==0||v.Status==1))?(double?)v.Value:null};}return data;
 }
 public static object Finish() {
  object restored=Restore();uint stop=0,close=0;bool drained=true;int lost=0,buffersLost=0;long finalEvents=0,finalErrors=0;bool ownedTrace=traceStarted;
  try {
   if(traceStarted){for(int i=0;i<3;i++){stop=ControlTraceW(session,sessionName,props,1);if(stop==0||stop==4201){traceStarted=false;break;}Thread.Sleep(100);}lost=Marshal.ReadInt32(props,88);buffersLost=Marshal.ReadInt32(props,100);}
   if(consumerThread!=null)drained=consumerThread.Join(10000);
   if(drained && consumer!=0 && consumer!=ulong.MaxValue){close=CloseTrace(consumer);if(close==0)consumer=0;}
   lock(Sync){if(events!=null)events.Flush();finalEvents=allSwitches;finalErrors=decodeErrors;}
  }finally{
   // Never free callback state while the consumer is still running.
   if(drained&&!traceStarted){if(props!=IntPtr.Zero){Marshal.FreeHGlobal(props);props=IntPtr.Zero;}if(events!=null){events.Dispose();events=null;}if(pdhQuery!=IntPtr.Zero){PdhCloseQuery(pdhQuery);pdhQuery=IntPtr.Zero;}}
  }
  return new{Restoration=restored,TraceStop=new{Owned=ownedTrace,Passed=(stop==0&&close==0&&drained&&processTraceResult==0&&lost==0&&buffersLost==0&&finalErrors==0),StopResult=stop,CloseResult=close,Drained=drained,EventsLost=lost,RealTimeBuffersLost=buffersLost,DecodedEvents=finalEvents,DecodeErrors=finalErrors},ProcessTraceResult=processTraceResult};
 }
}
