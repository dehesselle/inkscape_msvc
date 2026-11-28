# Builds libpotrace (the library part of potrace) without autotools.
cmake_minimum_required(VERSION 3.24)
project(potrace C)

set(POTRACE_VERSION "" CACHE STRING "Version string reported by potrace_version()")

add_library(potrace
    src/curve.c
    src/decompose.c
    src/potracelib.c
    src/trace.c
)
target_compile_definitions(potrace PRIVATE
    "VERSION=\"${POTRACE_VERSION}\""
    HAVE_INTTYPES_H=1
    _USE_MATH_DEFINES
)
target_include_directories(potrace PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/src>"
    "$<INSTALL_INTERFACE:include>"
)

# potracelib.h has no export macros; export the symbols libtool would export.
if(WIN32 AND BUILD_SHARED_LIBS)
    file(STRINGS src/libpotrace-export.sym symbols REGEX "^[A-Za-z_]")
    set(def "EXPORTS\n")
    foreach(symbol IN LISTS symbols)
        string(APPEND def "    ${symbol}\n")
    endforeach()
    file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/potrace.def" "${def}")
    target_sources(potrace PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/potrace.def")
endif()

install(TARGETS potrace
    RUNTIME DESTINATION bin
    LIBRARY DESTINATION lib
    ARCHIVE DESTINATION lib
)
install(FILES src/potracelib.h DESTINATION include)
