# Read by every script here that uses Docker ( . engine.sh ). Which engine that is stands in one place, the
# line KOS_ENGINE= in PATHS.txt. Empty: whatever "docker" uses by itself. An engine that is named there but
# does not answer stops the script, so that nothing ever ends up in another one unnoticed.
KOS_ENGINE="${KOS_ENGINE-$(sed -n 's/^KOS_ENGINE=//p' "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/PATHS.txt")}"
if [ -n "$KOS_ENGINE" ]; then
	export DOCKER_HOST="$KOS_ENGINE"
	docker version >/dev/null 2>&1 || { echo "FAIL  the engine of PATHS.txt does not answer: $KOS_ENGINE"; exit 1; }
	# Docker Desktop runs programs for 32 bit ARM by itself, a plain Linux engine has to be told how.
	if docker image inspect kindle-os-tools >/dev/null 2>&1; then
		docker run --rm --privileged kindle-os-tools sh -c '
			b=/proc/sys/fs/binfmt_misc; [ -e $b/register ] || mount -t binfmt_misc none $b
			grep -qs "interpreter.*qemu-arm" $b/* || printf %s ":qemu-arm:M::\\x7fELF\\x01\\x01\\x01\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x02\\x00\\x28\\x00:\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\x00\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\xfe\\xff\\xff\\xff:/usr/bin/qemu-arm-static:POCF" >$b/register' ||
			{ echo "FAIL  the engine cannot run programs for the Kindle's CPU"; exit 1; }
	fi
fi
