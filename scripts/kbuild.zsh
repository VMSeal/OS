#!/usr/bin/env zsh

REPO_PATH="/VMSealOS"
APORT_PATH="$REPO_PATH"/aports/main/linux-vmseal

cd "$APORT_PATH" && abuild deps && abuild -r
