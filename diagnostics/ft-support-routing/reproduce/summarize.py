from pathlib import Path
import tomllib,json,csv,statistics,hashlib,subprocess,contextlib,fcntl,datetime
R=Path('/home/jspitz/JSimplex.jl');S=R/'diagnostics/ft-support-routing';O=S/'results'
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def read(n):return tomllib.loads((O/n).read_text())
def csvout(n,rows):
 with (O/n).open('w',newline='') as f:
  w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
b=read('benchmark.toml');fresh=read('first-use.toml');v=read('validation.toml');sc=read('screen.toml');ex=read('export.toml')
assert all(x['passed'] for x in (b,fresh,v,sc,ex,read('unit-full.toml'),read('lifecycle.toml')))
records=b['records']+fresh['records'];assert len(records)==168
assert all(x['exact_output'] and x['factor_unchanged'] and x['mode_native_direct'] for x in records)
assert all(x['compile_seconds']==x['recompile_seconds']==0 for x in records)
assert len({(x['state'],x['scope'],x['repeat'],x['arm']) for x in records})==168
summary=[];stats={}
for scope in ('resident','cold_metadata','fresh_metadata'):
 totals={}
 for repeat in (1,2):
  subset=[x for x in records if x['scope']==scope and x['repeat']==repeat]
  assert len(subset)==28
  expected=[(state,arm) for state in (range(1,15) if repeat==1 else range(14,0,-1)) for arm in (('reference','candidate') if repeat==1 else ('candidate','reference'))]
  assert [(x['state'],x['arm']) for x in subset]==expected
  totals[repeat]={arm:sum(x['seconds']/x['calls'] for x in subset if x['arm']==arm) for arm in ('reference','candidate')}
 for state in range(1,15):
  d={(x['repeat'],x['arm']):x for x in records if x['state']==state and x['scope']==scope}
  times={(i,a):d[i,a]['seconds']/d[i,a]['calls']*1000 for i in (1,2) for a in ('reference','candidate')}
  row={'state':state,'scope':scope}
  for i in (1,2):
   row[f'reference_{i}_ms']=times[i,'reference'];row[f'candidate_{i}_ms']=times[i,'candidate'];row[f'change_{i}_pct']=100*(times[i,'candidate']/times[i,'reference']-1)
  row['ratio_of_means_change_pct']=100*(sum(times[i,'candidate'] for i in (1,2))/sum(times[i,'reference'] for i in (1,2))-1)
  summary.append(row)
 stats[scope]={'totals_seconds_equal_state_weight':totals,'change_pct':[100*(totals[i]['candidate']/totals[i]['reference']-1) for i in (1,2)],'ratio_of_means_pct':100*(sum(totals[i]['candidate'] for i in (1,2))/sum(totals[i]['reference'] for i in (1,2))-1)}
csvout('summary.csv',summary);csvout('resources.csv',records)
work=[]
for s in v['states']:
 c=s['candidate_counts'];r=s['reference_counts'];row={'state':s['state'],'iteration':s['iteration'],'age':s['age']}
 for prefix,counts in (('reference',r),('candidate',c)):
  for k in sorted(set().union(*(set(z['reference_counts'])|set(z['candidate_counts']) for z in v['states']))):row[prefix+'_'+k]=counts.get(k,0)
 row.update(s['memory']);row['u_quality_available']=s['u_quality_available'];row['u_quality_reliable']=s['u_quality_reliable'];work.append(row)
# Normalize memory fields absent on native-only states.
keys=list(dict.fromkeys(k for row in work for k in row));work=[{k:row.get(k,0) for k in keys} for row in work]
csvout('work-summary.csv',work)
(O/'summary-statistics.json').write_text(json.dumps(stats,indent=2)+'\n')
lines=['# Řídká podpora přímého FT – izolovaný pokus','',
'Prototyp zrychlil opakované celé jednotkové BTRAN nad uloženými stavy, ale přínos je nerovnoměrný a příprava metadat stojí další práci. Produkční kód se neměnil; nebylo spuštěno nové řešení LP. Z těchto dat nelze určit zrychlení celého runtime.mps.','',
'## Rozsah a numerická shoda','',
'Použit je poslední kandidát z `ft-btran-final-comparison/kernel-candidate`: lokální incidence, přesná cache koeficientů U, stabilní fyzické řádky, společné FTRAN, předaný spike, sloučené sestavení a přesné využití BTRAN. Nejde o současný produkční FT ani HH. Kernel/snapshot jsou vlastněné nezměněné kopie historického kandidáta. 14 skutečných uložených stavů má rozměr 22 351 a pochází z časné/střední části DSE redukovaného runtime. Chybí skutečné BFRT pravé strany, pozdní Devex, postsolve i váhy volání z celého solve.','',
'Původní serializované faktory mají starší rozložení polí. Export proto proběhl v přesném původním prostředí do obyčejných numerických polí. Obnovení pod aktuálním kandidátem nepoužívá LU ani solve LP. Skutečný jednotkový řádek BTRAN byl zpětně nalezen a na všech 14 stavech ověřen přesnou shodou původního jednotkového BTRAN s uloženým DSE rho. Původní vstupy zůstaly byteidentické.','',
f"Prošlo {read('unit-full.toml')['assertions']} cílených assertions a {v['assertions']} assertions na 14 stavech. Shodují se bitově výstup, pracovní vektory ve stejných fyzických souřadnicích, zachycený řádek/header pro aktualizaci U, původní kompenzovaná kontrola rezidua U včetně jejího scratch a rozhodnutí a následující jednotlivé i společné FTRAN. Všech 14 kontrol U bylo finite/reliable. Původní plná B/model v těchto 14 záznamech není, proto zde netvrdíme novou kontrolu reziduí plné B, všech pivotů/guardů ani certifikaci celého solve.",'',
f"Samostatný spojitý syntetický test má {read('lifecycle.toml')['assertions']} assertions: 12 skutečných výměn sloupce a dvě refaktorizace v každém rameni. Zachovává shodné zachycené mezivýsledky, rozhodnutí aktualizace a původní kontroly rezidua na známé plné B. Další testy pokrývají Float32 původní cestou, znaménka nul a explicitní nuly, husté podpory, nefinite replay, historii se swapy, aliasy, zakázaný alias pracovního vektoru, FTZ/změněné zaokrouhlování, kopii, atomické selhání refaktorizace, změnu rozměru a uvolnění staré L/faktoru. Optimalizovaná cesta je pouze Float64; pro BigFloat ani Float32 zde netvrdíme zrychlení.",'',
'## Co se mění','',
'Při jednotkovém BTRAN se dosažitelnost v U počítá z již udržované řádkové incidence. Zahrnuje uložené nuly; nic malého se neodstraňuje. V dosažitelných sloupcích zůstává původní pořadí aritmetiky; mimo podporu se zachovává znaménko nuly. Zachycení mezivýsledku pro aktualizaci U zůstává na původním místě. Celá FT historie se provádí původním pořadím a současně přenáší podporu. Pro Lᵀ vzniká reverzní celočíselný index jednou pro neměnnou L. Při zhoustnutí nebo nepodporovaném prostředí se použije původní cesta; po nefinite mezivýsledku se přehraje příslušný původní blok z nezměněného vstupu. Safeguards ani tolerance se nemění.','',
'Screening zahrnul i jednotlivý a párový FTRAN přes L/historii/U. Vstupující sloupec bývá velmi řídký, ale druhá DSE pravá strana někdy zhoustne. Proto tato první implementace mění jen jednotkové BTRAN; párový FTRAN zůstává původní.','',
'## Časy celého veřejného jednotkového BTRAN','',
'ARM64, Julia 1.13.0, 1 Julia/BLAS thread. Dva obrácené průchody pořadí stavů i ramen. Každý residentní záznam obsahuje 384 volání; oba studené rozsahy 48 volání. Warmup/kompilace mimo čas; ve všech 168 měřených záznamech compile/recompile=0. V čase zůstává veřejné volání, inicializace, route/discovery, původní capture/historie, dolní řešení, scaling, fallback a všechna příslušná správa metadat. Diagnostické work čítače jsou v měření vypnuty konstantou; `work-summary.csv` zachycuje první skutečné volání a tedy i sestavení indexu. Obě ramena mají stejný vnější přepínač a finally lookup do WeakKeyDict; reference jinak volá uložená původní numerická těla. Žádné odečítání režie.','',
'- **Resident:** fronty, masky a L-index jsou připravené; jejich první příprava je mimo tento rozsah.',
'- **Cold metadata:** zahrnuje invalidaci a validaci/přestavbu L-indexu po refaktorizaci; již vlastněné fronty/masky se zachovávají. Nezahrnuje jejich první alokaci ani původní LU/refaktorizaci.',
'- **Fresh metadata:** zahrnuje první alokaci/inicializaci kontextu, front a masek i L-index. Pro opakování prvního použití se před každým voláním odstraní starý kontext; toto odstranění je v obou ramenech zahrnuto. Konstrukce faktoru/LU je mimo tento rozsah.','',
'Součty níže dávají každému uloženému stavu stejnou váhu. Nejde o frekvence skutečného solve:','',
'| Rozsah | Δ pár 1 | Δ pár 2 | Poměr průměrných součtů |','|---|---:|---:|---:|']
for scope,st in stats.items():lines.append(f"| {scope} | {st['change_pct'][0]:+.2f} % | {st['change_pct'][1]:+.2f} % | {st['ratio_of_means_pct']:+.2f} % |")
lines+=['','Záporná změna znamená zkrácení času. Následující residentní časy jsou ms na celé BTRAN:','','| Stav | R1 → C1 (ms) | Δ1 | R2 → C2 (ms) | Δ2 |','|---|---:|---:|---:|---:|']
for row in summary:
 if row['scope']=='resident':lines.append(f"| {row['state']} | {row['reference_1_ms']:.4f} → {row['candidate_1_ms']:.4f} | {row['change_1_pct']:+.2f} % | {row['reference_2_ms']:.4f} → {row['candidate_2_ms']:.4f} | {row['change_2_pct']:+.2f} % |")
lines+=['','Všechny časy, obě studené varianty, procenta a poměry průměrů jsou v `summary.csv`; GC/kompilace/allocations/bytes/RSS po jednotlivých ramenech v `resources.csv`. Dvě opakování krátkých bloků mají omezenou průkaznost; zejména malé rozdíly a nativní kontrolní stavy 8/11 jsou šumové. Stavy 7 a 10 jsou jasné regresní případy a nesmějí z průměru zmizet.','',
'## Výpočetní práce a paměť','',
'Residentní měření má v obou ramenech 0 alokací/0 B na volání. Reference nealokuje ani ve studených rozsazích. Kandidát při obnově indexu alokuje podle stavu 0–14 objektů / 0–695 048 B na volání; při prvním kontextu 0–32 objektů / 0–1 058 808 B. GC čas všech měřených bloků byl 0 s, žádná kompilace ani rekompilace nebyla odečtena. Vlastněná dodatečná kapacita prototypu je 363 216–879 048 B na směrovaný faktor, ve stavech 8/11 nevzniká kontext. Neobsahuje nový numerický Float64 vektor: dvě bitové masky, dvě kapacitně omezené Int fronty a reverzní index L. `Base.summarysize(ctx)` je 0,90–2,09 MB a zahrnuje již existující sdílenou readonly L; nejde o přírůstek silně držené paměti celé úlohy. Kontext nemá zpětný silný odkaz na faktor. Po benchmarku/GC je počet weak entries 0; test potvrzuje uvolnění staré L po refaktorizaci.','',
'V každém volání přibývá průchod podpory a hranami, testování masek při plném průchodu sloupci U/L a přenos masky při původní permutaci/historii. Žádný nový basis solve ani problem-sized numerická kopie. U používá stávající incidenci a žádný nový trvalý U-index. Při novém L-indexu se přidává validace L/scalingu, dva průchody offdiag koeficienty, prefixový průchod a dočasný kurzor; invalidate uvolní index a referenci na starou L, fronty zůstanou pouze pro shodný rozměr. Při fallbacku se účtuje i neúspěšné hledání podpory/částečná aritmetika a následná původní práce.','',
'Příklad: ve stavu 14 aritmetika U klesá z 411 949 na 4 členy a L z 42 127 na 3, ale původních 35 875 operací historie i plné inicializace/permutace zůstávají. Ve stavu 10 se v U stále počítá 54 916 z 61 966 členů a L přejde na původní cestu; discovery se proto nevyplácí. Přesné čítače grafových návštěv, znamének nul, native fallbacků, historií a kopírování jsou zveřejněny; procento vynechaných členů není speedup.','',
'Peak RSS byl 687 198 208 B v resident/cold procesu a 660 721 664 B v samostatném fresh procesu. Je to maximum celého Julia procesu včetně načítání, kompilace, warmupu a rekonstruovaných faktorů, nikoli retained memory BTRAN. RSS nelze rozdílem po ramenou vykládat jako paměťový přírůstek prototypu.','',
'## Vývojová selhání a kontrola výsledků','',
'Všechny neúspěšné diagnostické pokusy/logy zůstaly zachovány. První launcher omylem spustil screening místo RED unit testu (není RED důkaz). Následující skutečný routing RED očekávaně selhal na chybějící řídké cestě; první GREEN měl chybný přepínač referenční fixture. První rozšířený unit měl dvě vady fixture: nativní kopie znovu odvodila ručně vypnutý prefix flag a lokální GC helper zachycoval okolní proměnné. První 14-state test porovnával fyzický scratch proti nativní kopii, která kanonizuje UpperRowOrder; všechny numerické výstupy/rezidua/capture prošly, ale 22 scratch/digest assertions selhalo kvůli jiným fyzickým souřadnicím. Opravený test obnovuje obě ramena ze stejných kanonických souřadnic a ponechává přísné assertions. Před každou opravou byl potvrzen konec a volné zámky, původní skripty/logy/reporty jsou v SHA archivech. Nešlo o opakování neoptimálního solve; žádné nové LP se neřešilo.','',
'Nezávislé read-only review nenašlo numerický ani vlastnický blocker. Našlo zbytečné O(n) kontexty před levným fallbackem a nepřesné čítače dělení/opakované inicializace; obojí opraveno před konečnou validací/měřením. Dodatečná první alokace kontextu byla na základě review změřena zvlášť. Novou zbytečnou práci oproti této opravě review neprokázalo; nutná discovery/údržba však přináší doložené regrese některých stavů.','',
'## Závěr','',
'Jde o doloženou příležitost pro některá jednotková BTRAN, nikoli o řádové zrychlení solveru. Dalším smysluplným krokem by byla lepší volba řídké/nativní cesty a následný celý solve; tento pokus je neprovedl. Bez BFRT/Devex/postsolve pokrytí a skutečného měření celého řešení nepřistupovat k integraci. Produkční zdroje, tolerance, safeguards a ostatní rozpracované změny zůstaly beze změny.']
(O/'interpretation.md').write_text('\n'.join(lines)+'\n')
print(json.dumps(stats,indent=2))
