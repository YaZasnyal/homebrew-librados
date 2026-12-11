class Librados < Formula
  desc "Native Ceph RADOS client library for macOS"
  homepage "https://docs.ceph.com/en/latest/rados/api/librados-intro/"
  url "https://download.ceph.com/tarballs/ceph-21.2.0.tar.gz"
  sha256 "82d3c02609161bde130c7c41c33c5f8b3b59185cdea77e7929bbde2cbc66e385"
  license any_of: ["LGPL-2.1-only", "LGPL-3.0-only"]

  version_scheme 1 # The previous formula packaged a 22.0 development snapshot.

  depends_on "cmake" => :build
  depends_on "ninja" => :build
  depends_on "pkgconf" => :build
  depends_on "python@3.14" => :build
  depends_on "snappy" => :build
  depends_on arch: :arm64
  depends_on "boost"
  depends_on :macos
  depends_on "openssl@3"

  # The options generator uses the pure-Python loader from the source distribution.
  resource "pyyaml-pure" do
    url "https://files.pythonhosted.org/packages/05/8e/961c0007c59b8dd7729d542c61a4d537767a59645b82a0b521206e1e25c2/pyyaml-6.0.3.tar.gz"
    sha256 "d76623373421df22fb4cf8817020cbb7ef15c725b9d5e45f17e189bfc384190f"
  end

  patch do
    file "patches/librados/macos-client.patch"
  end

  patch do
    file "patches/librados/client-only-cmake.patch"
  end

  def install
    resource("pyyaml-pure").stage buildpath/"pyyaml"
    ENV.prepend_path "PYTHONPATH", buildpath/"pyyaml/lib"

    disabled = %w[
      BABELTRACE BLUESTORE BREAKPAD CATCH2 CEPHFS FUSE JAEGER KRBD LIBCEPHFS
      LIBCEPHSQLITE LTTNG LZ4 MANPAGE MGR OPENLDAP QATLIB QATZIP RADOSGW RBD RDMA
      SYSTEMD TESTS XFS
    ]
    system "cmake", "-S", ".", "-B", "build", "-G", "Ninja", *std_cmake_args,
                    "-DCMAKE_POLICY_VERSION_MINIMUM=3.5", "-DWITH_LIBRADOS_ONLY=ON",
                    "-DWITH_SYSTEM_BOOST=ON",
                    "-DPython3_EXECUTABLE=#{formula_opt_bin("python@3.14")}/python3.14", "-DWITH_PYTHON3=3.14",
                    "-DOPENSSL_ROOT_DIR=#{formula_opt_prefix("openssl@3")}",
                    "-DCMAKE_BUILD_WITH_INSTALL_RPATH=ON", "-DCMAKE_INSTALL_RPATH=@loader_path/ceph",
                    "-DCMAKE_BUILD_WITH_INSTALL_NAME_DIR=ON", "-DCMAKE_INSTALL_NAME_DIR=#{opt_lib}",
                    *disabled.map { |feature| "-DWITH_#{feature}=OFF" }
    # Several client object targets include these generated headers without declaring the dependency.
    system "cmake", "--build", "build", "--target", "legacy-option-headers"
    system "cmake", "--build", "build", "--target", "librados"

    lib.install Dir["build/lib/librados*.dylib"]
    (lib/"ceph").install "build/lib/libceph-common.2.dylib"
    headers = %w[librados.h rados_types.h rados_types.hpp librados_fwd.hpp librados.hpp objclass.h
                 cls_flags.hpp cls_traits.hpp]
    (include/"rados").install headers.map { |header| "src/include/rados/#{header}" }
    buffer_headers = %w[buffer.h buffer_fwd.h inline_memory.h page.h crc32c.h]
    (include/"rados").install buffer_headers.map { |header| "src/include/#{header}" }

    (lib/"pkgconfig/librados.pc").write <<~EOS
      prefix=#{opt_prefix}
      libdir=${prefix}/lib
      includedir=${prefix}/include

      Name: librados
      Description: Ceph RADOS client library
      Version: #{version}
      Libs: -L${libdir} -lrados
      Cflags: -I${includedir}
    EOS
  end

  test do
    (testpath/"client.c").write <<~C
      #include <rados/librados.h>
      int main(void) {
        rados_t cluster;
        int major, minor, extra;
        rados_version(&major, &minor, &extra);
        if (major != LIBRADOS_VER_MAJOR || rados_create(&cluster, NULL) < 0) return 1;
        rados_shutdown(cluster);
        return 0;
      }
    C
    system ENV.cc, "client.c", "-I#{include}", "-L#{lib}", "-lrados", "-o", "client"
    system "./client"

    (testpath/"client.cc").write <<~CPP
      #include <rados/librados.hpp>
      int main() {
        librados::Rados cluster;
        return cluster.init(nullptr) < 0;
      }
    CPP
    system ENV.cxx, "-std=c++20", "client.cc", "-I#{include}", "-L#{lib}", "-lrados", "-o", "client-cxx"
    system "./client-cxx"
  end
end
