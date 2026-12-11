# homebrew-librados

A Homebrew tap for native Ceph `librados` on Apple Silicon macOS, for developing and testing applications that talk to a Ceph cluster directly from the Mac. An optional Docker Compose fixture provides a Linux Ceph cluster for local integration tests.

The tap packages the client library and public headers, not a Ceph server, RBD, CephFS, or an S3 gateway. Your application (including your own S3 implementation) runs natively and uses the RADOS API to access objects in the cluster.

This slim build excludes the optional compressor, crypto accelerator and erasure-code plugins. Use the default noncompressed messenger mode (`ms_osd_compress_mode = none`); compressed messenger traffic is not supported by this package. The default Ceph authentication and encryption paths use OpenSSL.

## Install the native client

Requirements: Apple Silicon, current Xcode Command Line Tools (`xcode-select --install`), and [Homebrew](https://brew.sh/). The source build takes time and disk space; there are no prebuilt bottles in this tap.

Install directly from GitHub (no manual clone required):

```sh
brew tap yazasnyal/librados https://github.com/YaZasnyal/homebrew-librados.git
brew install --build-from-source yazasnyal/librados/librados
brew test yazasnyal/librados/librados
```

For formula development, you can also tap a **committed** local checkout:

```sh
brew tap local/librados "file://$(pwd -P)"
brew install --build-from-source local/librados/librados
brew test local/librados/librados
```

Homebrew clones the tap, so commit formula changes and run `brew update` before reinstalling. To update an existing installation to the current release-based formula, run `brew update && brew upgrade librados`.

The expected client artifacts are under `$(brew --prefix librados)`:

- `include/rados/librados.h` and the companion public headers
- `lib/librados.dylib` with its required native runtime libraries
- `lib/pkgconfig/librados.pc` for build systems using pkg-config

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

Alternatively, with `pkgconf` installed, `pkg-config --cflags --libs librados` prints the required include and linker flags.

See the [C API reference](https://docs.ceph.com/en/latest/rados/api/librados/) and the actual [integration test](tests/smoke.c) for a connection and object I/O example.

## Run a local integration test

Start a disposable one-node Ceph cluster (localhost ports 3300 and 6800 must be free) with a running [Docker Desktop](https://www.docker.com/products/docker-desktop/) or another compatible Docker engine. Clone the repository if you have not already done so, then start the cluster:

```sh
git clone https://github.com/YaZasnyal/homebrew-librados.git
cd homebrew-librados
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

`CEPH_KEYRING` is optional when the config already identifies the keyring. The script defaults to `.ceph/ceph.conf`, `client.smoke`, and `librados-test`; set `LIBRADOS_PREFIX` to test an alternate installation. When running your own application from a different working directory, use absolute paths to the imported config and keyring. The exported config's keyring path is relative to this checkout's root; set an absolute `keyring` value in your local copy or override it through the client API.

Stop the cluster with `docker compose down` (retains data). To discard the test cluster and its stored data, use `docker compose down -v`. Imported credentials in `.ceph/` are local and must not be committed.

## Verification

Run [`./scripts/check.sh`](scripts/check.sh) to validate the formula's Ruby syntax, scripts and Compose configuration. It does not require a running Docker daemon and does not compile the library. The Homebrew test checks the installed library, and the separate smoke test verifies actual object I/O against a reachable cluster.

Verified on macOS 26.5.2 (arm64): Homebrew source installation of Ceph 21.2.0 (about 14 MB), Homebrew C and C++ tests, pkg-config discovery, Compose cluster startup, exported client credentials, and the default `./scripts/smoke-test.sh` using the installed Homebrew package all passed.

## Upstream and compatibility

The client formula builds the official stable [Ceph Umbrella 21.2.0 release archive](https://download.ceph.com/tarballs/ceph-21.2.0.tar.gz), verified against a pinned SHA-256 (upstream commit `b060042deb05d33e6cc358970cfb8221240bcf3e`). No fork checkout or development snapshot is downloaded.

Ceph 21.2.0 does not yet contain all the Apple Silicon portability fixes. The tap applies a local [client-side macOS backport](patches/librados/macos-client.patch) of changes from the upstream [porting PR series](https://github.com/ceph/ceph/pull/71232) and a small [client-only CMake patch](patches/librados/client-only-cmake.patch) to avoid building server components. The patch records its original upstream PRs. macOS remains a best-effort development platform without upstream Ceph CI; see the [Clyso macOS development guide](https://docs.clyso.com/docs/kb/general/ceph-development-macos/) for the port's limitations.

The [Docker fixture](compose.yaml) uses stable Ceph Tentacle 20.2.5. The client and server versions are intentionally distinct; the integration test is the compatibility check for this pairing. Neither the tap nor the fixture is intended for production deployments.
