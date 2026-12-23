#!/bin/zsh
# operate.sh <bundle id> <steps file> <out dir> : works the app on the simulator through its screen
mkdir -p $3; o=${3:A}; s=${2:A}; D=9DFE9950-49D5-4327-BFA6-4E13502635BA; rm -f $o/log.txt
TEST_RUNNER_APP=$1 TEST_RUNNER_STEPS=$s TEST_RUNNER_OUT=$o xcodebuild test-without-building -project <作業フォルダ>/ui/Operate.xcodeproj -scheme Operate -destination "id=$D" -derivedDataPath <作業フォルダ>/ui/dd > $o/xcodebuild.log 2>&1; echo "xcodebuild $?"; cat $o/log.txt
