#!/bin/zsh
# usage: look.sh <bundle id> <operate.sh> <out dir> : the compared screens of the app that is installed now, always with the
# same plants and the same status bar: list, add, empty (each a picture and the tree of its elements), and the list in dark.
set -eu
here=${0:A:h}; D=9DFE9950-49D5-4327-BFA6-4E13502635BA; I=$1; op=$2; o=$3; mkdir -p $o; o=${o:A}
xcrun simctl ui $D appearance light
xcrun simctl status_bar $D override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3
steps=$(mktemp)
print -l launch "wait 3" "shot list" "tree list" "tap plus" "wait 2" "shot add" "tree add" "slider 0.6" "wait 1" "shot add-moved" "tree add-moved" terminate > $steps
zsh $here/seed.sh $I > $o/plants.txt; zsh $op $I $steps $o/a; mv $o/a/*.png $o/; for t in list add add-moved; do mv $o/a/$t.txt $o/$t.txt; done
xcrun simctl ui $D appearance dark; print -l launch "wait 3" "shot dark" terminate > $steps; zsh $op $I $steps $o/a; mv $o/a/dark.png $o/
xcrun simctl ui $D appearance light; zsh $here/seed.sh $I empty; print -l launch "wait 3" "shot empty" "tree empty" terminate > $steps; zsh $op $I $steps $o/a; mv $o/a/empty.png $o/a/empty.txt $o/
rm -rf $o/a $steps; ls $o
