# Proložené pravé strany v přímém FT

Tato sestava navazuje na ft-adaptive-ftran-gc-cache a zapojuje skalární
proložené uložení z ft-pair-simd. Dvě pole dvojic vlastní stávající
stav PairFT. Původní režim lze vybrat přepínačem FT_PAIR_LAYOUT=separate.
Proložený kernel využívá stávající výběr společného FTRANu a jeho
původní fallback pro alias a nepodporovaný režim aritmetiky.

reproduce/worker.jl je vstupní bod v připnutém projektu snapshot.
Použitá konfigurace a přepínače jsou v aktuálním manifestu prototypu.
reproduce/audit.py spouští cílenou kontrolu a tři nové audity kandidáta
a porovnává je s připnutými referenčními audity. Potřebuje čerstvé
výstupy. Výchozí referenční manifest je archivován v reproduce/reference.json.

plain-check.jl kontroluje nulu alokací na třech uložených stavech bez
auditních přepočtů. verify-and-designate.py ověřuje hotové výsledky
před přesměrováním aktuálního prototypu. Do referenčního manifestu
se přebírají nové audity afiro, sc50a a runtime.
