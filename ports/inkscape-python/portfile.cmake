# CPython from python.org's NuGet package "python" (not the embeddable package:
# its ._pth file makes Python ignore PYTHONPATH, through which Inkscape gives
# extensions inkex) in tools/inkscape-python, with the PyPI packages of
# requirements.txt installed by its own pip. pycairo and pygobject install
# into the same site-packages. Release only: PyPI has no wheels for a debug
# Python, and extensions run in a process of their own.
set(VCPKG_BUILD_TYPE release)
set(VCPKG_POLICY_EMPTY_INCLUDE_FOLDER enabled)
# numpy's wheel has a numpy.pc for building against its C API, in site-packages.
set(VCPKG_POLICY_SKIP_PKGCONFIG_CHECK enabled)

set(wheels_dir "${CURRENT_BUILDTREES_DIR}/wheels")
file(REMOVE_RECURSE "${wheels_dir}")
file(MAKE_DIRECTORY "${wheels_dir}")
set(requirements "")
set(source_packages "")

# Called by sources.cmake: a file pip installs (wheel or source package).
function(inkscape_python_package name version file url sha512)
    vcpkg_download_distfile(path URLS "${url}" FILENAME "${file}" SHA512 "${sha512}")
    file(COPY "${path}" DESTINATION "${wheels_dir}")
    set(requirements ${requirements} "${name}==${version}" PARENT_SCOPE)
    if(NOT file MATCHES "\\.whl$")
        set(source_packages ${source_packages} "${name}" PARENT_SCOPE)
    endif()
endfunction()
# A file pip only needs to build source packages.
function(inkscape_python_build_package name version file url sha512)
    vcpkg_download_distfile(path URLS "${url}" FILENAME "${file}" SHA512 "${sha512}")
    file(COPY "${path}" DESTINATION "${wheels_dir}")
endfunction()
include("${CMAKE_CURRENT_LIST_DIR}/sources.cmake")

vcpkg_download_distfile(nupkg
    URLS "https://api.nuget.org/v3-flatcontainer/python/${VERSION}/python.${VERSION}.nupkg"
    FILENAME "python.${VERSION}.nupkg.zip"
    SHA512 "${PYTHON_NUGET_SHA512}"
)
vcpkg_extract_source_archive(SOURCE_PATH ARCHIVE "${nupkg}" NO_REMOVE_ONE_LEVEL)

set(python_dir "${CURRENT_PACKAGES_DIR}/tools/${PORT}")
file(COPY "${SOURCE_PATH}/tools/" DESTINATION "${python_dir}")

# Only the pinned files: no index, every requirement with its version. pip's
# dependency check makes sure that sources.cmake is complete. Source packages
# are built in an isolated environment from the build packages.
string(REPLACE ";" "," no_binary "${source_packages}")
if(no_binary STREQUAL "")
    set(no_binary ":none:")
endif()
vcpkg_execute_required_process(
    COMMAND "${python_dir}/python.exe" -I -m pip install
        --isolated --disable-pip-version-check --no-cache-dir --no-compile --no-warn-script-location
        --no-index --find-links "${wheels_dir}"
        --only-binary=:all: "--no-binary=${no_binary}"
        ${requirements}
    WORKING_DIRECTORY "${CURRENT_BUILDTREES_DIR}"
    LOGNAME "pip-install-${TARGET_TRIPLET}"
)

# The console scripts' launchers have the absolute path of this python.exe.
file(REMOVE_RECURSE "${python_dir}/Scripts")
# Byte code is compiled where Python runs (Inkscape's install compiles it).
file(GLOB_RECURSE entries LIST_DIRECTORIES true "${python_dir}/*")
foreach(entry IN LISTS entries)
    get_filename_component(name "${entry}" NAME)
    if(name STREQUAL "__pycache__" AND IS_DIRECTORY "${entry}")
        file(REMOVE_RECURSE "${entry}")
    endif()
endforeach()

# The packages import (their binary modules load).
vcpkg_execute_required_process(
    COMMAND "${python_dir}/python.exe" -I -B -c "import lxml.etree, numpy, PIL.Image, scour.scour, zstandard, msgpack, charset_normalizer, requests, bs4"
    WORKING_DIRECTORY "${CURRENT_BUILDTREES_DIR}"
    LOGNAME "import-check-${TARGET_TRIPLET}"
)

vcpkg_install_copyright(FILE_LIST "${SOURCE_PATH}/tools/LICENSE.txt")
