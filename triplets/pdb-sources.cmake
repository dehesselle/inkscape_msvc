# Post-portfile include of the x64-windows overlay triplet (docs/DESIGN.md,
# "Dependency sources"). It runs in the scope of each port's build, after
# portfile.cmake and before vcpkg's post-build checks.
#
# The PDBs of a package record the absolute paths of the files compiled into
# it, below the buildtrees folder of the vcpkg root. vcpkg removes buildtrees
# (--clean-after-build) and never restores them from a binary cache, so this
# packs the files that the package's debug information names into
# share/<port>/pdb-sources.tar.xz, with paths relative to the buildtrees
# folder. setup.ps1 unpacks them there on a developer's machine.
# That only works with the same vcpkg root everywhere, so a build below any
# other root fails: a package with other paths must never reach a binary cache
# under the same ABI.
#
# Sources of the list: srctool -r (Debugging Tools for Windows) for the PDBs,
# and the paths in the CodeView data of static libraries (/Z7), which have no
# PDB of their own. Only files below buildtrees/<port> that exist are packed;
# a compressed archive also keeps the absolute paths in generated headers
# away from vcpkg's absolute-path check.

set(z_ink_root "C:/ink-vcpkg")
set(z_ink_buildtrees "${z_ink_root}/buildtrees")

file(TO_CMAKE_PATH "${CURRENT_BUILDTREES_DIR}" z_ink_port_buildtrees)
string(TOLOWER "${z_ink_port_buildtrees}" z_ink_lower)
string(TOLOWER "${z_ink_buildtrees}/${PORT}" z_ink_expected)
if(NOT z_ink_lower STREQUAL z_ink_expected)
    message(FATAL_ERROR
        "The buildtrees of ${PORT} are in ${CURRENT_BUILDTREES_DIR}, not ${z_ink_buildtrees}/${PORT}.\n"
        "inkscape_msvc builds its dependencies with vcpkg in ${z_ink_root} only: the PDBs record source "
        "paths below it, and developers get the sources there (docs/MANUAL.md).")
endif()

cmake_host_system_information(RESULT z_ink_kits
    QUERY WINDOWS_REGISTRY "HKLM/SOFTWARE/Microsoft/Windows Kits/Installed Roots" VALUE KitsRoot10 VIEW 64_32)
if(NOT z_ink_kits)
    set(z_ink_kits "C:/Program Files (x86)/Windows Kits/10")
endif()
file(TO_CMAKE_PATH "${z_ink_kits}" z_ink_kits)
set(z_ink_srctool "${z_ink_kits}/Debuggers/x64/srcsrv/srctool.exe")

file(GLOB_RECURSE z_ink_pdbs "${CURRENT_PACKAGES_DIR}/*.pdb")
file(GLOB_RECURSE z_ink_libs "${CURRENT_PACKAGES_DIR}/*.lib")
if(z_ink_pdbs AND NOT EXISTS "${z_ink_srctool}")
    message(FATAL_ERROR "${z_ink_srctool} not found: install the Debugging Tools for Windows (scripts/provision-build-machine.ps1).")
endif()

# Candidate paths, each from the prefix "c:/ink-vcpkg/buildtrees/<port>/" on.
set(z_ink_candidates "")
string(TOLOWER "${z_ink_buildtrees}/${PORT}/" z_ink_prefix)
function(z_ink_collect text)
    string(REPLACE "\\" "/" text "${text}")
    string(REPLACE ";" "" text "${text}")
    string(REGEX MATCHALL "[^\r\n]+" lines "${text}")
    set(found "")
    foreach(line IN LISTS lines)
        string(TOLOWER "${line}" lower)
        string(FIND "${lower}" "${z_ink_prefix}" pos)
        if(pos GREATER_EQUAL 0)
            string(SUBSTRING "${line}" ${pos} -1 path)
            string(STRIP "${path}" path)
            list(APPEND found "${path}")
        endif()
    endforeach()
    set(z_ink_candidates ${z_ink_candidates} ${found} PARENT_SCOPE)
endfunction()

foreach(z_ink_pdb IN LISTS z_ink_pdbs)
    execute_process(COMMAND "${z_ink_srctool}" -r "${z_ink_pdb}"
        OUTPUT_VARIABLE z_ink_out ERROR_QUIET)
    z_ink_collect("${z_ink_out}")
endforeach()
foreach(z_ink_lib IN LISTS z_ink_libs)
    # Static libraries keep CodeView data per object; file names are plain
    # strings in it. Import libraries have none.
    file(STRINGS "${z_ink_lib}" z_ink_strings REGEX "[Ii][Nn][Kk]-[Vv][Cc][Pp][Kk][Gg][\\/][Bb][Uu][Ii][Ll][Dd][Tt][Rr][Ee][Ee][Ss]")
    list(JOIN z_ink_strings "\n" z_ink_out)
    z_ink_collect("${z_ink_out}")
endforeach()

# Existing regular files, relative to the buildtrees folder, without build
# products (the CodeView data also names object files and PDBs).
list(REMOVE_DUPLICATES z_ink_candidates)
set(z_ink_files "")
foreach(z_ink_path IN LISTS z_ink_candidates)
    cmake_path(NORMAL_PATH z_ink_path)
    cmake_path(GET z_ink_path EXTENSION LAST_ONLY z_ink_ext)
    string(TOLOWER "${z_ink_ext}" z_ink_ext)
    if(z_ink_ext MATCHES "^\\.(obj|o|pdb|lib|exp|dll|exe|res|idb|pch|ilk|tlog|log)$")
        continue()
    endif()
    if(EXISTS "${z_ink_path}" AND NOT IS_DIRECTORY "${z_ink_path}")
        string(LENGTH "${z_ink_buildtrees}/" z_ink_len)
        string(SUBSTRING "${z_ink_path}" ${z_ink_len} -1 z_ink_rel)
        list(APPEND z_ink_files "${z_ink_rel}")
    endif()
endforeach()
list(REMOVE_DUPLICATES z_ink_files)
list(LENGTH z_ink_files z_ink_count)

if(z_ink_count GREATER 0)
    set(z_ink_list "${CURRENT_BUILDTREES_DIR}/pdb-sources-${TARGET_TRIPLET}.txt")
    list(JOIN z_ink_files "\n" z_ink_text)
    file(WRITE "${z_ink_list}" "${z_ink_text}\n")
    set(z_ink_archive "${CURRENT_PACKAGES_DIR}/share/${PORT}/pdb-sources.tar.xz")
    file(MAKE_DIRECTORY "${CURRENT_PACKAGES_DIR}/share/${PORT}")
    vcpkg_execute_required_process(
        COMMAND "${CMAKE_COMMAND}" -E tar cJf "${z_ink_archive}" --format=gnutar "--files-from=${z_ink_list}"
        WORKING_DIRECTORY "${z_ink_buildtrees}"
        LOGNAME "pdb-sources-${TARGET_TRIPLET}"
    )
    file(SIZE "${z_ink_archive}" z_ink_size)
    math(EXPR z_ink_size "${z_ink_size} / 1024")
    message(STATUS "pdb-sources: ${z_ink_count} files, ${z_ink_size} KiB (share/${PORT}/pdb-sources.tar.xz)")
else()
    list(LENGTH z_ink_pdbs z_ink_pdb_count)
    message(STATUS "pdb-sources: no source files (${z_ink_pdb_count} PDBs)")
endif()
