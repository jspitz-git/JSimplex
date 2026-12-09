# Práce a paměť skalárního proloženého FTRANu

Změna zasahuje pouze volání společného FTRANu v dosavadním Float64
prototypu. Dvě pole dvojic patří existujícímu stavu daného workspace.
Inicializují se prázdná, rozšíří se při prvním použití a znovu se
používají. Stav neurčuje vlastnictví faktoru ani L nebo U. Na rozměru
22 351 je logický payload 715 232 B navíc. Paměť roste s rozměrem
živého workspace, nikoli s počtem pivotů nebo refaktorizací.

Proložené uložení vzniká ve stávajícím průchodu při škálování a při
permutaci mezi L a U. Výstupní průchod zapisuje také dva původní
pracovní vektory, a tedy přidává 2n zápisů kvůli jejich zachování.
Konstrukce pohledu na první hodnotu pro spike je konstantní a původní
ukládání spike má nadále vlastní slot. Nepřibyl samostatný průchod
maticí, basis solve, konverze přesnosti ani kopie faktoru. Kandidát
využívá stávající stav a nepotřebuje nový globální slovník. Ověření
aliasu a režimu zaokrouhlení je konstantní na volání. Pole se při
návratu na původní větev nepoužijí.

Původní kontroly a pořadí aritmetiky zůstávají. Audit zavolá původní
adaptivní L a U včetně jejich původních nezávislých aritmetických
kontrol a porovná bitově oba mezivýsledky. Přepočet, jehož účelem je
ověření, se v obyčejném režimu neprovádí. Auditní časy nelze použít
k vyhodnocení izolovaného zrychlení.

U předchozího odděleného přehrání celého párového FTRANu, které
zahrnovalo i rozbalení a uložení obou pracovních vektorů, skalární
varianta na 14 stavech zrychlila o 2,62 % a 5,46 %. Přesná procenta
patří této sadě přehrání. Integrace vyžaduje vlastnictví scratch
v běžném PairFT stavu a ověření stejných numerických rozhodnutí
na kandidátní trajektorii.
