# Příprava pravých stran v párovém FTRANu

[Integrovaná smyčka](reproduce/rhs.jl) zpracuje v původním pořadí
obě pravé strany při permutaci a škálování před substitucí L.
Způsob škálování zvolí před smyčkou, hodnotu škály načte pro obě
strany společně. Dělení zůstává dělením. Do stávajícího proloženého
bufferu uloží obě vypočtené hodnoty beze změny.

U každé hodnoty Float64 se znaménko odmaskuje jen pro test absolutní
hodnoty. Exponent ze samých jedniček vylučuje nekonečna a NaN.
Samostatné porovnání původních bitů vylučuje zápornou nulu z řídké
větve. Obě nuly se vynechávají v počtu nenulových hodnot, každý
nenulový podnormální prvek se započítá. Původní postup dále rozhoduje
o použití řídké substituce nezávisle pro obě strany.

[Zapojení](reproduce/loader.jl) ponechává původní smyčku pro audit
adaptivního FTRANu, nevyhovující typy polí a jiné režimy výpočtu.
Dřívější kontroly aliasů, rozměrů, aritmetického prostředí, uloženého
faktoru a záložního řešiče zůstávají na svém místě. Tolerance se
nezměnily. Pole `paired_rhs_bits` v protokolu potvrzuje instalaci
podpory. Počet porovnání s původním výpočtem `paired_rhs_checks`
je nenulový pouze ve zvláštním ověřovacím běhu na začátku medium.mps.

## Práce a paměť

V každém způsobilém párovém volání zůstává jediný průchod všemi řádky.
Nepřibývá další řešení soustavy, kopie ani trvale držené pole.
Při výměně báze a refaktorizaci nevzniká žádná údržba. V testu řídkých
i hustých vektorů do velikosti 343 462 byla příprava po zahřátí bez
alokací. Při kontrole jsem nenašel zbytečnou práci ani dodatečnou paměť
v běžném výpočtu. Jen kontrolní běh navíc přepočítá původní výrazy.

Ve [dvou obrácených párech před integrací](../ft-paired-rhs-full/README.md)
na celém medium.mps při FT/240 klesl čas přípravy ze 103,719 na 97,919 s
a ze 104,375 na 97,886 s. V každém běhu šlo o 172 891 volání. Měření
zahrnuje výběr škálování a společné načtení škály. Časy celého řešení
se změnily o −16,27 a +24,09 s. Úspora přípravy 5,91 % je doložená,
vliv na celé řešení zůstává nejistý.

## Ověření

Z kořene pracovní kopie spusťte ověření uložených podkladů.

```sh
python3 -B diagnostics/ft-paired-rhs-integrated/reproduce/audit.py
```

[Porovnání definic](reproduce/compare-live.jl) kontroluje specializaci
měřeného výpočtu, volbu větve a shodu původního jádra po dosazení
záložní cesty. [Testy](reproduce/fixtures.jl) zahrnují obě škálování,
výjimečné hodnoty, náhodné bitové vzory, meze polí a alokace.
[Kontrola měření](reproduce/measured.py) ověřuje původní záznamy
obou párů proti [archivované referenci](previous-prototype.json).
Odtud pochází certifikace celého medium.mps.

[Devět ověřovacích běhů po integraci](results/integration-verification.json)
zahrnuje modely afiro a sc50a, běžný režim i audit runtime.mps při FT/240,
audit při FT/640, oba režimy monitoru, vstup pro velký model a prvních
2 400 pivotů medium.mps při FT/240. Na nich se v každém párovém volání
kontrolovaly bity obou připravených vektorů, příznaky a počty nenulových
hodnot i výsledek substituce L. Zachováno bylo i 25 kontrol po U.
