# Debug libraries for multi-configuration generators (the msvc-vs preset).
#
# The vcpkg toolchain can only put one variant first in the search paths. With
# a multi-configuration generator CMAKE_BUILD_TYPE is empty and the release
# variant wins, so pkg_check_modules() and find_library() return release
# libraries (lib/) for every configuration. The Debug configuration would then
# link the release C++ libraries (glibmm, gtkmm, ...) against the debug C++
# runtime. Packages with CMake config files (Boost, double-conversion, ...)
# are not affected: they set IMPORTED_LOCATION_DEBUG themselves.
#
# This file is included through CMAKE_PROJECT_INCLUDE, after every project()
# call. At the end of each project directory it rewrites every library path
# under <installed>/<triplet>/lib in the link interfaces of the imported
# targets of that directory, and at the end of the top-level directory also in
# the link libraries and link interfaces of all targets of the project, into
#   $<$<CONFIG:Debug>:<debug library>>$<$<NOT:$<CONFIG:Debug>>:<release library>>
# and sets IMPORTED_LOCATION_DEBUG and IMPORTED_IMPLIB_DEBUG of imported
# targets that only have a release IMPORTED_LOCATION or IMPORTED_IMPLIB.
# The debug library is debug/lib/<name>.lib or, as vcpkg names some of them,
# debug/lib/<name>d.lib.
#
# Not reached: imported targets of directories without a project() call
# (autotrace's PkgConfig::GLIB: glib-2.0, intl), which are invisible outside
# their directory, and Iconv::Charset, whose vcpkg wrapper names the release
# library for $<CONFIG:DEBUG>. These are C libraries whose debug and release
# DLLs have the same names, and an import library only names the DLL, so the
# Debug build still loads the debug DLLs.

get_property(_inkscape_msvc_multi_config GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(NOT _inkscape_msvc_multi_config)
    return()
endif()

# Sets <out> to the debug variant of a release library under
# <installed>/<triplet>/lib, or to "" if <path> is none.
function(_inkscape_msvc_debug_path path out)
    set(prefix "${VCPKG_INSTALLED_DIR}/${VCPKG_TARGET_TRIPLET}")
    set(debug "")
    if(path MATCHES "^${prefix}/lib/([^/]+)\\.lib$")
        set(name "${CMAKE_MATCH_1}")
        foreach(candidate "${prefix}/debug/lib/${name}.lib" "${prefix}/debug/lib/${name}d.lib")
            if(EXISTS "${candidate}")
                set(debug "${candidate}")
                break()
            endif()
        endforeach()
        if(NOT debug)
            message(WARNING "inkscape_msvc: no debug variant of ${path}; Debug links the release library.")
        endif()
    endif()
    set(${out} "${debug}" PARENT_SCOPE)
endfunction()

# Maps one link item; private dependencies of static libraries come
# wrapped in $<LINK_ONLY:...>.
function(_inkscape_msvc_debug_item item out)
    set(result "${item}")
    if(item MATCHES "^\\$<LINK_ONLY:(.+)>$")
        _inkscape_msvc_debug_item("${CMAKE_MATCH_1}" inner)
        set(result "$<LINK_ONLY:${inner}>")
    else()
        _inkscape_msvc_debug_path("${item}" debug)
        if(debug)
            set(result "$<$<CONFIG:Debug>:${debug}>$<$<NOT:$<CONFIG:Debug>>:${item}>")
        endif()
    endif()
    set(${out} "${result}" PARENT_SCOPE)
endfunction()

function(_inkscape_msvc_debug_target target)
    foreach(property INTERFACE_LINK_LIBRARIES LINK_LIBRARIES)
        get_target_property(items ${target} ${property})
        if(NOT items)
            continue()
        endif()
        set(mapped "")
        set(changed FALSE)
        foreach(item IN LISTS items)
            _inkscape_msvc_debug_item("${item}" new)
            if(NOT new STREQUAL item)
                set(changed TRUE)
            endif()
            list(APPEND mapped "${new}")
        endforeach()
        if(changed)
            set_property(TARGET ${target} PROPERTY ${property} "${mapped}")
        endif()
    endforeach()
    # Imported targets of find modules (FindIntl, FindIconv, ...) that only
    # have a configuration-independent location.
    get_target_property(imported ${target} IMPORTED)
    if(imported)
        foreach(property IMPORTED_LOCATION IMPORTED_IMPLIB)
            get_target_property(location ${target} ${property})
            get_target_property(location_debug ${target} ${property}_DEBUG)
            if(location AND NOT location_debug)
                _inkscape_msvc_debug_path("${location}" debug)
                if(debug)
                    set_property(TARGET ${target} PROPERTY ${property}_DEBUG "${debug}")
                endif()
            endif()
        endforeach()
    endif()
endfunction()

function(_inkscape_msvc_debug_directory dir)
    get_property(targets DIRECTORY "${dir}" PROPERTY BUILDSYSTEM_TARGETS)
    foreach(target IN LISTS targets)
        get_target_property(type ${target} TYPE)
        if(NOT type STREQUAL "UTILITY")
            _inkscape_msvc_debug_target(${target})
        endif()
    endforeach()
    get_property(subdirs DIRECTORY "${dir}" PROPERTY SUBDIRECTORIES)
    foreach(subdir IN LISTS subdirs)
        _inkscape_msvc_debug_directory("${subdir}")
    endforeach()
endfunction()

function(_inkscape_msvc_debug_imported dir)
    get_property(imported DIRECTORY "${dir}" PROPERTY IMPORTED_TARGETS)
    foreach(target IN LISTS imported)
        get_target_property(alias ${target} ALIASED_TARGET)
        if(NOT alias)
            _inkscape_msvc_debug_target(${target})
        endif()
    endforeach()
endfunction()

# Deferred calls run in the order they were scheduled, so the top-level
# directory's imported targets come first, then all targets of the project.
cmake_language(DEFER CALL _inkscape_msvc_debug_imported "${CMAKE_CURRENT_SOURCE_DIR}")
if(CMAKE_CURRENT_SOURCE_DIR STREQUAL CMAKE_SOURCE_DIR)
    cmake_language(DEFER CALL _inkscape_msvc_debug_directory "${CMAKE_SOURCE_DIR}")
endif()
