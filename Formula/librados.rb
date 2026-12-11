class Librados < Formula
  desc "Native Ceph RADOS client library for macOS"
  homepage "https://docs.ceph.com/en/latest/rados/api/librados-intro/"
  # The macOS port in ceph/ceph#71232 is based on the Vampire development series.
  url "https://github.com/dvanders/ceph/archive/87f400d933e94364710614c0f17fa9c58300bd23.tar.gz"
  version "22.0.0-macos.20261130"
  sha256 "7c4c3e3d5cf04b148e7f70a9005686977348778385d7bd5521c07a23ca1ba7a1"
  license any_of: ["LGPL-2.1-only", "LGPL-3.0-only"]

  depends_on "cmake" => :build
  depends_on "ninja" => :build
  depends_on "pkgconf" => :build
  depends_on "python@3.14" => :build
  depends_on "snappy" => :build
  depends_on "zstd" => :build
  depends_on arch: :arm64
  depends_on "boost"
  depends_on :macos
  depends_on "openssl@3"

  # These two submodules are pinned by the Ceph source revision above.
  resource "fmt" do
    url "https://github.com/ceph/fmt/archive/123913715afeb8a437e6388b4473fcc4753e1c9a.tar.gz"
    sha256 "95f89f1eb3b53478417185afc0b7e3d40ec889687af86e890da20068534d29f7"
  end

  resource "xxHash" do
    url "https://github.com/ceph/xxHash/archive/e573d4d2aaeaba0f3e5a0a9a54144a1f2b4b56e7.tar.gz"
    sha256 "714198f8441f56eeaec0f287c2a846ee2f07c646e9d8e40cf2bb8b2e759d2830"
  end

  # The options generator uses the pure-Python loader from the source distribution.
  resource "pyyaml-pure" do
    url "https://files.pythonhosted.org/packages/05/8e/961c0007c59b8dd7729d542c61a4d537767a59645b82a0b521206e1e25c2/pyyaml-6.0.3.tar.gz"
    sha256 "d76623373421df22fb4cf8817020cbb7ef15c725b9d5e45f17e189bfc384190f"
  end

  # Configure the client graph without traversing the daemon and plugin build trees.
  patch :DATA

  def install
    %w[fmt xxHash].each { |name| resource(name).stage buildpath/"src"/name }
    resource("pyyaml-pure").stage buildpath/"pyyaml"
    ENV.prepend_path "PYTHONPATH", buildpath/"pyyaml/lib"

    disabled = %w[
      BABELTRACE BLUESTORE BREAKPAD CATCH2 CEPHFS FUSE JAEGER KRBD LIBCEPHFS
      LIBCEPHSQLITE LTTNG LZ4 MANPAGE MGR OPENLDAP QATLIB QATZIP RADOSGW RBD RDMA
      SYSTEMD TESTS XFS
    ]
    system "cmake", "-S", ".", "-B", "build", "-G", "Ninja", *std_cmake_args,
                    "-DCMAKE_POLICY_VERSION_MINIMUM=3.5", "-DWITH_LIBRADOS_ONLY=ON",
                    "-DWITH_SYSTEM_BOOST=ON", "-DWITH_SYSTEM_ZSTD=ON", "-DENABLE_GIT_VERSION=OFF",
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

__END__
--- a/src/CMakeLists.txt
+++ b/src/CMakeLists.txt
@@ -233,7 +233,9 @@
 endif()
 
 # add BLAKE3 before we clobber CMAKE_ASM_COMPILER
-add_subdirectory(BLAKE3/c EXCLUDE_FROM_ALL)
+if(NOT WITH_LIBRADOS_ONLY)
+  add_subdirectory(BLAKE3/c EXCLUDE_FROM_ALL)
+endif()
 
 include(SIMDExt)
 if(HAVE_INTEL)
@@ -768,6 +770,19 @@
 
 add_subdirectory(include)
 add_subdirectory(librados)
+if(WITH_LIBRADOS_ONLY)
+  set_target_properties(ceph-common PROPERTIES INSTALL_NAME_DIR "@rpath")
+  add_library(erasure_code OBJECT erasure-code/ErasureCodePlugin.cc)
+  add_library(compressor_objs OBJECT compressor/Compressor.cc)
+  target_link_libraries(compressor_objs legacy-option-headers)
+  if(CMAKE_C_BYTE_ORDER STREQUAL "LITTLE_ENDIAN")
+    set(CEPH_LITTLE_ENDIAN 1)
+  else()
+    set(CEPH_BIG_ENDIAN 1)
+  endif()
+  configure_file(include/config-h.in.cmake ${CMAKE_BINARY_DIR}/include/acconfig.h)
+  return()
+endif()
 add_subdirectory(neorados)
 
 if(WITH_LIBRADOSSTRIPER)
--- a/src/cls/CMakeLists.txt
+++ b/src/cls/CMakeLists.txt
@@ -55,6 +55,9 @@
   lock/cls_lock_types.cc
   lock/cls_lock_ops.cc)
 add_library(cls_lock_client STATIC ${cls_lock_client_srcs})
+if(WITH_LIBRADOS_ONLY)
+  return()
+endif()
 
 
 # cls_otp
