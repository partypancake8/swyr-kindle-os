# kindle.sh: read by install.sh and remove.sh. The login over the cable, and the lock that keeps two scripts from using the Kindle at once.
login() {
	ssh -F /dev/null -o BatchMode=yes -o IdentitiesOnly=yes -i /Users/owner/.ssh/kindle-login-owner \
		-o HostKeyAlias='[192.0.2.10]:2223' -o UserKnownHostsFile=/Users/owner/.ssh/kindle-login-known_hosts \
		-o StrictHostKeyChecking=yes -o ConnectTimeout=8 -o ServerAliveInterval=10 -p 2223 root@10.55.0.2 "$@"
}
# With UI_LOCK_HELD=1 whoever calls holds the lock already.
lock() {
	[ -z "$UI_LOCK_HELD" ] || return 0
	mkdir /Users/owner/kindle-tmp/kindle-control/device.lock.d 2>/dev/null || {
		echo "the Kindle is in use: $(cat /Users/owner/kindle-tmp/kindle-control/device.lock.d/owner.txt 2>/dev/null). Nothing done."
		exit 3
	}
	echo "ui, $(date)" >/Users/owner/kindle-tmp/kindle-control/device.lock.d/owner.txt
	trap unlock EXIT
}
unlock() {
	[ -z "$UI_LOCK_HELD" ] || return 0
	trap - EXIT
	rm /Users/owner/kindle-tmp/kindle-control/device.lock.d/owner.txt
	rmdir /Users/owner/kindle-tmp/kindle-control/device.lock.d
}
