# Přímé čtení ověřené diagonály při substituci Uᵀ

Řídký BTRAN Float64 čte diagonálu přímo z poslední položky sloupce,
pokud existující cache potvrzuje platný seznam sloupců a konečné nenulové
diagonály. Nedosažitelný řádek s kladnou diagonálou si ponechá `+0.0`
z přípravy jednotkové pravé strany. Se zápornou diagonálou se zapíše `-0.0`.
V dosažitelných sloupcích se odčítá a dělí v původním pořadí.

Platí původní podmínky aritmetického prostředí, dosažitelnosti a konečnosti.
Při neověřené cache, husté nebo krátké větvi a při numerické výjimce se
použije příslušný původní průchod. Kandidát využívá stávající seznam sloupců
a pracovní vektor. Jeden test cache na řídké volání umožní vynechat opakovaný
test pozice diagonály ve smyčce. Čítače a přímé porovnávání s obecnou cestou
jsou aktivní v auditu. [Předchozí prototyp](previous-prototype.json)

## Ověření

Cílené testy prošly pro neplatnou i zneplatněnou cache, jiný seznam sloupců,
obě znaménka nul a podnormální diagonály. Původní audity `afiro`, `sc50a`
a `runtime.mps` při FT/240 i `runtime.mps` při FT/640 zopakovaly otisky
pivotů a numerických kontrol. Audit FT/640 ověřil
646,94 milionu čtení diagonály a 117,86 milionu vynechaných zápisů `+0.0`.

| Celé řešení `runtime.mps` při FT/640 s aktivním monitorem | Reference | Integrace |
| --- | ---: | ---: |
| První pár | 106,828 s | 107,931 s |
| Obrácený pár | 101,677 s | 103,006 s |

Oba páry zopakovaly 31 565 iterací a 53 refaktorizací. Běželo se postupně
na jádře 2 s jedním vláknem Julie a BLAS. Kumulativní alokace byly v obou
větvích přibližně 11,92 GB. Pasivní režim zopakoval 31 945 iterací a
53 refaktorizací. Dřívější cílené měření `medium.mps` při FT/240 naměřilo
zkrácení substituce Uᵀ o 12,6 % a 3,4 %.
[Výsledky integrace](results/summary.json) · [Časování Uᵀ na medium.mps](../ft-upper-diagonal-shortcut/results/summary.json)

Integrovaný běh `medium.mps` při FT/240 zopakoval 172 925 iterací,
744 refaktorizací, bitově shodný cíl a otisk primárního řešení.
Skončil jako `OPTIMAL` a prošel původní certifikací při primární a duální
toleranci 10⁻⁷ a nulové toleranci 10⁻¹².
[Výsledek běhu](results/medium-240-refactor-shortcut-1.toml)

## Reprodukce

Čerstvé měření potřebuje prázdný adresář `results`. Ověření existujících
výsledků použije argument `summarize`.

```sh
python3 diagnostics/ft-upper-diagonal-integrated/run.py
python3 diagnostics/ft-upper-diagonal-integrated/run.py summarize
python3 diagnostics/ft-upper-diagonal-integrated/reproduce/audit.py
```
