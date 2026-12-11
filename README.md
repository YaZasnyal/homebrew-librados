# homebrew-librados

A Homebrew tap for native Ceph `librados` on Apple Silicon macOS, for developing and testing applications that talk to a Ceph cluster directly from the Mac. An optional Docker Compose fixture provides a Linux Ceph cluster for local integration tests.

The tap packages the client library and public headers, not a Ceph server, RBD, CephFS, or an S3 gateway. Your application (including your own S3 implementation) runs natively and uses the RADOS API to access objects in the cluster.

## Install the native client

Requirements: Apple Silicon, current Xcode Command Line Tools (`xcode-select --install`), and [Homebrew](https://brew.sh/). The source build takes time and disk space; there are no prebuilt bottles in this tap.

From the root of a **committed** local checkout:

```sh
brew tap local/librados "file://$(pwd -P)"
brew install --build-from-source local/librados/librados
brew test local/librados/librados
```

Homebrew clones the tap, so commit formula changes and run `brew update` before reinstalling.

When sharing a published GitHub repository, replace `OWNER` with its actual owner:

```sh
brew tap OWNER/librados
brew install --build-from-source OWNER/librados/librados
brew test OWNER/librados/librados
```

The expected client artifacts are under `$(brew --prefix librados)`:

- `include/rados/librados.h` and the companion public headers
- `lib/librados.dylib` with its required native runtime libraries

Check that the dylib is native and inspect its dependencies:

```sh
prefix="$(brew --prefix librados)"
file -L "$prefix/lib/librados.dylib"
otool -L "$prefix/lib/librados.dylib"
```

For a C application using `#include <rados/librados.h>`, compile and link as follows (replace `main.c` with your source file):

```sh
prefix="$(brew --prefix librados)"
cc -I"$prefix/include" main.c -L"$prefix/lib" -lrados \
   -Wl,-rpath,"$prefix/lib" -o main
```

See the [C API reference](https://docs.ceph.com/en/latest/rados/api/librados/) and the actual [integration test](tests/smoke.c) for a connection and object I/O example.

## Run a local integration test

Start a disposable one-node Ceph cluster (localhost ports 3300 and 6800 must be free) with a running [Docker Desktop](https://www.docker.com/products/docker-desktop/) or another compatible Docker engine. Run these commands from the checkout root:

```sh
docker compose up -d --wait
mkdir -p .ceph
docker compose cp ceph:/var/lib/ceph/client/. .ceph
./scripts/smoke-test.sh
```

If your installation uses the standalone Compose command, replace `docker compose` with `docker-compose`.

The [smoke test](scripts/smoke-test.sh) compiles a native executable, connects as `client.smoke` to the `librados-test` pool, writes a unique object, reads and compares binary data, deletes it, and checks that it is absent. It is an end-to-end RADOS check (not an S3 API test).

For an existing Ceph cluster, supply configuration and credentials for a writable test pool instead of running Docker:

```sh
CEPH_CONF=/path/to/ceph.conf CEPH_KEYRING=/path/to/client.keyring \
CEPH_CLIENT=client.my-test CEPH_POOL=my-test-pool ./scripts/smoke-test.sh
```

`CEPH_KEYRING` is optional when the config already identifies the keyring. The script defaults to `.ceph/ceph.conf`, `client.smoke`, and `librados-test`; set `LIBRADOS_PREFIX` to test an alternate installation.

Stop the cluster with `docker compose down` (retains data). To discard the test cluster and its stored data, use `docker compose down -v`. Imported credentials in `.ceph/` are local and must not be committed.

## Verification

Run [`./scripts/check.sh`](scripts/check.sh) to validate the formula's Ruby syntax, scripts and Compose configuration. It does not require a running Docker daemon and does not compile the library. The Homebrew test checks the installed library, and the separate smoke test verifies actual object I/O against a reachable cluster.

## Upstream and compatibility

The client formula uses version `22.0.0-macos.20261130` (Vampire development code), pinned to the [Ceph Apple Silicon port revision `87f400d`](https://github.com/ceph/ceph/commit/87f400d933e94364710614c0f17fa9c58300bd23). The upstream [porting PR #71232](https://github.com/ceph/ceph/pull/71232) records native builds and RADOS smoke tests on macOS 27.2. This is development code with pending upstream patches, not the standard stable Ceph source release; macOS is not covered by upstream Ceph CI. The [Clyso macOS development guide](https://docs.clyso.com/docs/kb/general/ceph-development-macos/) explains the port and its limitations.

The [Docker fixture](compose.yaml) uses stable Ceph Tentacle 20.2.5. The client and server versions are intentionally distinct; the integration test is the compatibility check for this pairing. Neither the tap nor the fixture is intended for production deployments.
