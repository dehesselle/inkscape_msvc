# vcpkg's x64-windows triplet (triplets/x64-windows.cmake at the baseline),
# with one addition: after each portfile, pdb-sources.cmake puts the source
# files that the package's debug information names into the package
# (docs/DESIGN.md, "Dependency sources").
set(VCPKG_TARGET_ARCHITECTURE x64)
set(VCPKG_CRT_LINKAGE dynamic)
set(VCPKG_LIBRARY_LINKAGE dynamic)
set(VCPKG_PROVIDED_FORTRAN ON)

list(APPEND VCPKG_POST_PORTFILE_INCLUDES "${CMAKE_CURRENT_LIST_DIR}/pdb-sources.cmake")
