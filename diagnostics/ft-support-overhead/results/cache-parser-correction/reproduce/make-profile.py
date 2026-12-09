from pathlib import Path
p=Path(__file__).with_name('reference-route.jl');s=p.read_text();original=s
edits=[]
def edit(old,new):
 global s
 assert s.count(old)==1,old[:100];s=s.replace(old,new);edits.append((old,new))
edit('function upper!(f,rhs,columns,order)\n','function upper!(f,rhs,columns,order)\n _pc_gate=Main.StageClock.start()\n')
edit('note("upper_environment_fallback");return','Main.StageClock.finish!("upper.gate",_pc_gate);note("upper_environment_fallback");return')
edit('note("upper_short_suffix");return','Main.StageClock.finish!("upper.gate",_pc_gate);note("upper_short_suffix");return')
edit(' c=context(f);c.active=false;clear!(c.upper,c.uq)',' Main.StageClock.finish!("upper.gate",_pc_gate);_pc_u=Main.StageClock.start()\n c=context(f);c.active=false;clear!(c.upper,c.uq)')
edit('note("upper_graph_visits",edges);note("upper_dense_fallback")','Main.StageClock.finish!("upper.discovery",_pc_u);note("upper_graph_visits",edges);note("upper_dense_fallback")')
edit(' note("upper_graph_visits",edges);terms=0;',' Main.StageClock.finish!("upper.discovery",_pc_u);_pc_ua=Main.StageClock.start()\n note("upper_graph_visits",edges);terms=0;')
edit('   note("upper_nonfinite_replay");','   Main.StageClock.finish!("upper.arithmetic",_pc_ua);note("upper_nonfinite_replay");')
edit(' c.active=true;note("upper_sparse")',' Main.StageClock.finish!("upper.arithmetic",_pc_ua)\n c.active=true;note("upper_sparse")')
edit(' budget=max(32,c.n÷5);cursor=1;edges=0',' _pc_l=Main.StageClock.start()\n budget=max(32,c.n÷5);cursor=1;edges=0')
edit('note("lower_graph_visits",edges);note("lower_dense_fallback")','Main.StageClock.finish!("lower.discovery",_pc_l);note("lower_graph_visits",edges);note("lower_dense_fallback")')
edit(' note("lower_graph_visits",edges)\n L=b.lower',' Main.StageClock.finish!("lower.discovery",_pc_l);_pc_la=Main.StageClock.start()\n note("lower_graph_visits",edges)\n L=b.lower')
edit('    note("lower_nonfinite_replay");','    Main.StageClock.finish!("lower.arithmetic_scale",_pc_la);note("lower_nonfinite_replay");')
edit(' note("lower_sparse");',' Main.StageClock.finish!("lower.arithmetic_scale",_pc_la)\n note("lower_sparse");')
edit('function finish!(destination,f,order,c)\n','function finish!(destination,f,order,c)\n _pc_fp=Main.StageClock.start()\n')
edit(' for (target,origin,multiplier) in Iterators.reverse(cache.operations)',' Main.StageClock.finish!("finish.permute_support",_pc_fp);_pc_fh=Main.StageClock.start()\n for (target,origin,multiplier) in Iterators.reverse(cache.operations)')
edit('   note("history_nonfinite_replay");','   Main.StageClock.finish!("finish.history_support",_pc_fh);note("history_nonfinite_replay");')
edit(' note("history_operations_scanned",history_scanned);destination',' Main.StageClock.finish!("finish.history_support",_pc_fh)\n note("history_operations_scanned",history_scanned);destination')
back=s
for old,new in reversed(edits):assert back.count(new)==1;back=back.replace(new,old)
assert back==original
Path(__file__).with_name('profile-route.jl').write_text(s)
print('profile clock annotations inverse-exact',len(edits))
