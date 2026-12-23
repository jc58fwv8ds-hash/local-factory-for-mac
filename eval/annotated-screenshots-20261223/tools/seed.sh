#!/bin/zsh
# usage: seed.sh <bundle id> [empty] : the same three plants before every pair of pictures (バジル 残り1日, モンステラ 残り14日,
# ポトス 2日遅れ), or none. The app must have been opened once and be closed.
set -eu
D=9DFE9950-49D5-4327-BFA6-4E13502635BA; S="$(xcrun simctl get_app_container $D $1 data)/Library/Application Support/PlantStore.store"; [[ -f $S ]]
now=$(( $(date -j -f %Y-%m-%dT%H:%M:%S $(date +%Y-%m-%dT12:00:00) +%s) - 978307200 ))
plants="INSERT INTO ZPLANT VALUES(1,1,1,3,$((now-2*86400)),'バジル',X'00000000000000000000000000000001');
INSERT INTO ZPLANT VALUES(2,1,1,19,$((now-5*86400)),'モンステラ',X'00000000000000000000000000000002');
INSERT INTO ZPLANT VALUES(3,1,1,7,$((now-9*86400)),'ポトス',X'00000000000000000000000000000003');"
[[ ${2:-} == empty ]] && plants=""
sqlite3 "$S" "BEGIN; DELETE FROM ZPLANT; $plants UPDATE Z_PRIMARYKEY SET Z_MAX=3 WHERE Z_NAME='Plant'; COMMIT; PRAGMA wal_checkpoint(TRUNCATE);" "select ZNAME,ZINTERVAL,datetime(ZLASTWATERED+978307200,'unixepoch','localtime') from ZPLANT"
