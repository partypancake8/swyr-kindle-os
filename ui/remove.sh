#!/bin/bash
# remove.sh   takes the whole swyr look off the Kindle again, by exact file names, and starts the reader again.
# The look changed no setting, so there is none to put back.
cd "$(dirname "$0")" || exit 1
. ./kindle.sh
lock
login /bin/sh -s <take-off.sh || { echo "not everything could be taken off"; exit 1; }
login /bin/sh -s <restart-reader.sh
echo "taken off"
