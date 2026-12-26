#!/bin/sh
# Hands the password given to a script (--password or KOS_PASSWORD) to ssh. Used by lib.sh only.
printf '%s\n' "$KOS_PASSWORD"
