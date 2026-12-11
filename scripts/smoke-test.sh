#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

prefix=${LIBRADOS_PREFIX:-$(brew --prefix librados)}
config=${CEPH_CONF:-.ceph/ceph.conf}
client=${CEPH_CLIENT:-client.smoke}
pool=${CEPH_POOL:-librados-test}

if [ ! -f "$prefix/include/rados/librados.h" ] || [ ! -f "$prefix/lib/librados.dylib" ]; then
    echo "librados headers or dylib missing in $prefix; install the formula or set LIBRADOS_PREFIX" >&2
    exit 1
fi
if [ ! -r "$config" ]; then
    echo "Ceph config not readable: $config; start the test cluster or set CEPH_CONF" >&2
    exit 1
fi

build=$(mktemp -d "${TMPDIR:-/tmp}/librados-smoke.XXXXXXXX")
trap 'rm -rf "$build"' EXIT
trap 'exit 1' HUP INT TERM

clang -std=c11 -Wall -Wextra -Werror \
    -I"$prefix/include" tests/smoke.c \
    -L"$prefix/lib" -lrados -Wl,-rpath,"$prefix/lib" \
    -o "$build/smoke"

object="librados-smoke-$(uuidgen)"
set -- "$config" "$client" "$pool" "$object"
if [ -n "${CEPH_KEYRING:-}" ]; then
    set -- "$@" "$CEPH_KEYRING"
fi
"$build/smoke" "$@"
