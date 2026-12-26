#!/bin/bash
# The login to the pretend Kindle: runs its argument there (see pretend-kindle.sh).
export DOCKER_HOST=$(sed -n 's/^KOS_ENGINE=//p' "$(dirname "$0")/../PATHS.txt")
exec docker exec -i pretend-kindle /kin "$1"
