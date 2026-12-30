#!/bin/sh
# Where the native app's memory goes with 8 tabs, and after closing 7. For looking, not for reported numbers.
cd "$(dirname "$0")"; D=$(mktemp -d); mkdir $D/h; printf "PROMPT='%%%% '\n" > $D/h/.zshrc; python3 - $D <<'P'
import json,sys
D=sys.argv[1]; one=[['until','% ?$'],['type','seq 1 2000'],['key','return'],['until','\n2000\n'],['wait',150]]
s=[['until','% ?$'],['retina'],['size',1412,850]]+one+([['cmd','t']]+one)*7+[['wait',4000],['mark','8'],['wait',7000]]+[['cmd','w']]*7+[['wait',4000],['mark','1'],['wait',7000],['quit']]
open(D+'/s','w').write('\n'.join(map(json.dumps,s)))
P
env -i HOME=$D/h SHELL=/bin/zsh PATH=/usr/bin:/bin IRBIS_SCRIPT=$D/s IRBIS_OUT=$D/o IRBIS_PROJECT=$D/h USER=$USER ../native/build/IrbisDriver.app/Contents/MacOS/Irbis 2>/dev/null & P=$!
for k in 8 1; do until grep -q "\"mark\":\"$k\"" $D/o 2>/dev/null; do sleep .2; done; echo "== $k tabs"; vmmap -summary $P 2>/dev/null | awk '/Physical footprint:/{print} /REGION TYPE/{f=1} f' | awk '$0 ~ /[0-9.]+M/ ' | cut -c1-105; heap $P 2>/dev/null | grep -cE " TermView " ; done; wait $P; rm -r $D
