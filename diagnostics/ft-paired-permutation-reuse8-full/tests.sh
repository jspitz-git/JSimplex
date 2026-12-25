set -eu
d=$(dirname "$0")
mkdir -p "$d/results"
for a in 0 1; do
 FT_ADAPT_AUDIT=$a julia --startup-file=no --compiled-modules=existing -O1 -g0 --project=diagnostics/ft-ftran-history-integrated/snapshot "$d/fixtures.jl" >"$d/results/fixtures-$a.log" 2>&1 || { tail -20 "$d/results/fixtures-$a.log"; exit 1; }
 tail -2 "$d/results/fixtures-$a.log"
done
