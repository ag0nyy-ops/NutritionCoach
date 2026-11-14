#!/bin/zsh
# Final review screenshots: SEEDED data only (never the real-data copy), dark, 16 scenes -> $OUT/s01..s16.png
R=${0:A:h:h:h}; S=$R/tools/sim
OUT=${OUT:-$R/shots/review4}   # git-ignored; override with OUT=...
mkdir -p $OUT; rm -f $OUT/*.png(N)
D=0501AD80-121D-4BD1-A8A1-BB1C778AF7E6
zsh $S/first_launch_sim.sh >/dev/null 2>&1
xcrun simctl ui $D appearance dark
SEED=(-seedDemoWeights YES -seedDemoFood YES -seedDemoExpenditure YES -seedDemoStrategy YES)
Lz="-UIPreferredContentSizeCategoryName UICTContentSizeCategoryL"; XL="-UIPreferredContentSizeCategoryName UICTContentSizeCategoryXL"
shot() { local n=$1; shift; sh $S/snap.sh rv_tmp "$@" && cp $R/shots/rv_tmp.png $OUT/$n.png; }
RESET=1 shot s01 $SEED $=Lz
shot s02 $=Lz -scrollTo energy
shot s03 $=Lz -openRoute weight
shot s04 $=Lz -openRoute bodyFat
shot s05 $=Lz -startTab food
shot s06 $=Lz -startTab food -openAddFood YES
shot s07 $=Lz -startTab plan
shot s08 $=Lz -startTab plan -strategyRoute tweak
shot s09 $=Lz -startTab search -globalQuery chicken
shot s10 $=Lz -openSettings YES
shot s11 $=Lz -startTab food -openAddFood YES -openSheet detail
shot s12 $=XL
shot s13 $=XL -startTab food
shot s14 $=Lz -openRoute energy
shot s15 $=Lz -startTab plan -strategyRoute phases
shot s16 $=Lz -openRoute calories
rm -f $R/shots/rv_tmp.png
ls $OUT | wc -l
