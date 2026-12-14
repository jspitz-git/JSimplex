# Hranice odloženého dělení při výměnách řádků

Reference je přímý FT `ff8e3958` na `medium.mps` při FT/240,
s udržovanou hranicí odloženého dělení při výstupu. Pokus používá
jádro 2 ARM64 a jedno vlákno Julie i BLAS. První běh udržuje původní
i kandidátní hranici nad stejným faktorem a průběžně používá
kandidáta. Na 49 stavech se obě hranice přehrají se stejnými pravými
stranami šestkrát v každém z dvojice obrácených pořadí.

Při potvrzené aktualizaci FT se logické sloupce a jejich fyzické
diagonální řádky přesunou společně. Následná výměna s pracovním řádkem
mění koeficienty. Stávající obnova její změny již zachycuje při
průchodu dotčenými sloupci a zvlášť potvrzuje poslední sloupec.
Kandidát proto i po výměně odvodí hranici z ověřeného posunu
a zkrátí ji při zápisu každé nově neověřené diagonály. Při ztrátě
potvrzení se stejně jako dříve použije konzervativní hranice.
Zůstávají původní kontroly, tolerance, omezené prodloužení
hranice o nejvýše 64 položek a záložní substituce.

| Metrika do 12 000 pivotů | Reference | Kandidát |
|---|---:|---:|
| Podíl návštěv sloupců v odloženém úseku | 67,15 % | 98,56 % |
| Čtení při prodlužování hranice | 317 552 | 11 939 |

Běh zaznamenal 2 397 přírůstkových obnov s výměnou řádku.
Nová hranice se na všech 49 vzorkovaných stavech rovnala maximu
ověřenému nezávislým průchodem. Substituce s výstupem klesla při
přehrání z 0,914 na 0,824 ms a z 0,926 na 0,823 ms v obráceném
pořadí. Průměrná úspora byla 9,87 % a 11,13 %, medián po stavech
3,49 % a 4,47 %. Zrychlení se v jednotlivých stavech lišilo.

Kandidát používá stávající pole a stejný postup přírůstkové
údržby. Diagnostika drží také stínovou původní hranici jen pro
porovnání. Jádra při přehrání nealokovala. Oba výstupy i oba
pracovní vektory se bitově shodovaly s původní substitucí.
Živý běh zopakoval všech 200 bodů trajektorie a 50 refaktorizací.

[Výsledky údržby hranice](results/medium-screen.summary.json)

## Pořadí výstupní permutace

Samostatné přehrání na 49 stavech ponechalo původní hranici a měnilo
pouze pořadí při zápisu výsledku. Pořadí podle fyzických řádků
změnilo čas substituce s výstupem o +0,85 % a −0,20 %.
Pořadí podle cílových pozic přidalo 3,67 % a 4,43 %. Vzorky
prošly bitovým porovnáním obou výstupů i obou pracovních vektorů.

Párová měření pokrývají počáteční úsek a vlastní substituci s výstupem.
Čas celého řešení přijde do srovnání až při měření úplných běhů.

[Výsledky pořadí výstupu](../ft-paired-upper-output-order-screen/results/medium-screen.summary.json)
