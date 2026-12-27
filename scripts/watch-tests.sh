#!/bin/sh
# Experiment: run hosted tests and watch them in the test host's window
# (AppleHost/TestWatch.swift). Run from the worktree root:
#   sh scripts/watch-tests.sh [AppleHostTests/<Class>[/<test>]]
set -eu
TEST_RUNNER_NOIRPX_TEST_WATCH=1 exec xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \
  -configuration Debug -destination platform=macOS,arch=arm64 -derivedDataPath DerivedData/mac \
  CODE_SIGNING_ALLOWED=NO -only-testing:"${1:-AppleHostTests/LevelCompleteTransitionTests}" \
  -parallel-testing-enabled NO test
