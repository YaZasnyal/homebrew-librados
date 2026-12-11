#!/usr/bin/env bash
set -euo pipefail
umask 077
cd /var/lib/ceph

mon=mon/ceph-a
osd=osd/ceph-0
mkdir -p "$mon" "$osd" client
if [[ ! -s admin.keyring ]]; then
    ceph-authtool --create-keyring admin.keyring -n client.admin --gen-key \
        --cap mon 'allow *' --cap osd 'allow *' --cap mgr 'allow *'
fi
if [[ ! -d "$mon/store.db" ]]; then
    ceph-authtool --create-keyring mon.keyring -n mon. --gen-key --cap mon 'allow *'
    ceph-authtool mon.keyring --import-keyring admin.keyring
    monmaptool --create --clobber --enable-all-features --fsid "$(ceph-conf --lookup fsid)" \
        --addv a v2:127.0.0.1:3300 monmap
    ceph-mon -i a --mkfs --monmap monmap --keyring mon.keyring
fi

ceph-mon -i a -f &
mon_pid=$!
trap 'kill "$mon_pid" ${osd_pid:+"$osd_pid"} 2>/dev/null || true; wait' EXIT
trap 'exit 0' TERM INT
timeout 60 ceph mon stat

if [[ ! -s osd.uuid ]]; then
    uuidgen > osd.uuid
fi
if [[ ! -s "$osd/keyring" ]]; then
    ceph-authtool --create-keyring "$osd/keyring" -n osd.0 --gen-key
fi
uuid=$(cat osd.uuid)
secret=$(ceph-authtool "$osd/keyring" -n osd.0 --print-key)
printf '{"cephx_secret":"%s"}' "$secret" | ceph osd new "$uuid" 0 -i -
if [[ ! -e "$osd/ready" ]]; then
    ceph-osd -i 0 --mkfs --osd-uuid "$uuid"
fi
ceph-osd -i 0 -f &
osd_pid=$!

ceph osd pool create librados-test 1 1 replicated
ceph osd pool application enable librados-test rados
ceph auth get-or-create client.smoke mon 'allow r' osd 'allow rwx pool=librados-test' \
    -o client/ceph.client.smoke.keyring
cat > client/ceph.conf <<'EOF'
[global]
    mon host = v2:127.0.0.1:3300
[client.smoke]
    keyring = .ceph/ceph.client.smoke.keyring
EOF
timeout 90 rados -p librados-test put bootstrap-check /dev/null
touch /run/ceph/ready
wait -n "$mon_pid" "$osd_pid"
