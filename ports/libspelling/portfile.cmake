vcpkg_check_linkage(ONLY_DYNAMIC_LIBRARY)

string(REGEX MATCH [[^[0-9]+\.[0-9]+]] VERSION_MAJOR_MINOR "${VERSION}")
vcpkg_download_distfile(ARCHIVE
    URLS
        "https://download.gnome.org/sources/libspelling/${VERSION_MAJOR_MINOR}/libspelling-${VERSION}.tar.xz"
        "https://www.mirrorservice.org/sites/ftp.gnome.org/pub/GNOME/sources/libspelling/${VERSION_MAJOR_MINOR}/libspelling-${VERSION}.tar.xz"
    FILENAME "GNOME-libspelling-${VERSION}.tar.xz"
    SHA512 c31420c0fcf267d7cf06341551a08cdef65a5b2dbc92e381c0d258620008aface63079427c2f7aca265d189ed1fef57c8ba9026eff97db92cc534fcac3edc220
)

vcpkg_extract_source_archive(SOURCE_PATH ARCHIVE "${ARCHIVE}")

# No option turns off the demo program (test/, which needs unistd.h) and the
# unit tests (testsuite/).
vcpkg_replace_string("${SOURCE_PATH}/meson.build" "subdir('test')\nsubdir('testsuite')" "")
# The library exports its API with __declspec(dllexport) only for meson's
# compiler id msvc; clang-cl's is clang-cl.
vcpkg_replace_string("${SOURCE_PATH}/meson.build" "if cc.get_id() == 'msvc'" "if cc.get_id() in ['msvc', 'clang-cl']")

# libspelling uses g_autoptr, g_autofree and glib_typeof throughout, which GLib
# only provides for GCC and Clang, so it builds with clang-cl (MSVC ABI and C
# runtime) and MSVC's linker of the Visual Studio instance vcpkg builds with.
# Only this port does; its binary cache key has the triplet's compiler (cl).
# clang-cl's version comes with that pinned Visual Studio version.
file(TO_CMAKE_PATH "$ENV{VCINSTALLDIR}" vc_dir)
file(TO_CMAKE_PATH "$ENV{VCToolsInstallDir}" vc_tools_dir)
set(clang_cl "${vc_dir}/Tools/Llvm/x64/bin/clang-cl.exe")
set(msvc_link "${vc_tools_dir}/bin/Hostx64/x64/link.exe")
if(NOT EXISTS "${clang_cl}")
    message(FATAL_ERROR "libspelling builds with clang-cl, which is not in ${vc_dir}. "
        "Add the Visual Studio component \"C++ Clang Compiler for Windows\" "
        "(Microsoft.VisualStudio.Component.VC.Llvm.Clang); scripts/provision-build-machine.ps1 does.")
endif()
set(VCPKG_CHAINLOAD_TOOLCHAIN_FILE "${CURRENT_BUILDTREES_DIR}/clang-cl-toolchain.cmake")
# libspelling turns -Wundef into an error, and GLib's headers test __GNUC__,
# which clang-cl doesn't define, in #if.
string(APPEND VCPKG_C_FLAGS " -Wno-undef")
string(APPEND VCPKG_CXX_FLAGS " -Wno-undef")   # vcpkg wants both or neither
# Compilers first: vcpkg's windows.cmake adapts its flags to clang-cl.
file(WRITE "${VCPKG_CHAINLOAD_TOOLCHAIN_FILE}" "set(CMAKE_C_COMPILER \"${clang_cl}\")
set(CMAKE_CXX_COMPILER \"${clang_cl}\")
set(CMAKE_LINKER \"${msvc_link}\")
include(\"${SCRIPTS}/toolchains/windows.cmake\")
")

vcpkg_configure_meson(
    SOURCE_PATH "${SOURCE_PATH}"
    OPTIONS
        -Denchant=enabled
        -Ddocs=false
        -Dintrospection=disabled
        -Dvapi=false
        -Dsysprof=false
        -Dinstall-static=false
    ADDITIONAL_BINARIES
        glib-genmarshal='${CURRENT_HOST_INSTALLED_DIR}/tools/glib/glib-genmarshal'
        glib-mkenums='${CURRENT_HOST_INSTALLED_DIR}/tools/glib/glib-mkenums'
        glib-compile-resources='${CURRENT_HOST_INSTALLED_DIR}/tools/glib/glib-compile-resources${VCPKG_HOST_EXECUTABLE_SUFFIX}'
)
vcpkg_install_meson()
vcpkg_copy_pdbs()
vcpkg_fixup_pkgconfig()

file(REMOVE_RECURSE "${CURRENT_PACKAGES_DIR}/debug/include" "${CURRENT_PACKAGES_DIR}/debug/share")
vcpkg_install_copyright(FILE_LIST "${SOURCE_PATH}/COPYING")
