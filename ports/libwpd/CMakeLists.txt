# Build of libwpd for vcpkg (upstream builds with autotools).
# Sources and flags follow src/lib/Makefile.am (every source in src/lib);
# the .pc file comes from the upstream template.
cmake_minimum_required(VERSION 3.21)
project(libwpd VERSION 0.10.3 LANGUAGES CXX)

set(API_VERSION "${PROJECT_VERSION_MAJOR}.${PROJECT_VERSION_MINOR}")
find_package(Boost REQUIRED)
find_path(REVENGE_INCLUDE_DIR librevenge/librevenge.h PATH_SUFFIXES librevenge-0.0 REQUIRED)
find_library(REVENGE_LIBRARY revenge-0.0 REQUIRED)

file(GLOB sources CONFIGURE_DEPENDS src/lib/*.cpp)
add_library(wpd ${sources})
set_target_properties(wpd PROPERTIES OUTPUT_NAME "wpd-${API_VERSION}")
target_include_directories(wpd PRIVATE inc src/lib "${REVENGE_INCLUDE_DIR}")
target_compile_definitions(wpd PRIVATE LIBWPD_BUILD=1 _CRT_SECURE_NO_WARNINGS)
if(BUILD_SHARED_LIBS)
    # The API header exports with DLL_EXPORT and LIBWPD_BUILD.
    target_compile_definitions(wpd PRIVATE DLL_EXPORT)
endif()
if(MSVC)
    target_compile_options(wpd PRIVATE /wd4251 /wd4275)
endif()
target_link_libraries(wpd PRIVATE Boost::headers "${REVENGE_LIBRARY}")
install(TARGETS wpd RUNTIME DESTINATION bin LIBRARY DESTINATION lib ARCHIVE DESTINATION lib)
install(DIRECTORY inc/ DESTINATION "include/libwpd-${API_VERSION}" FILES_MATCHING PATTERN "*.h")

set(prefix "${CMAKE_INSTALL_PREFIX}")
set(exec_prefix "\${prefix}")
set(libdir "\${exec_prefix}/lib")
set(includedir "\${prefix}/include")
set(VERSION "${PROJECT_VERSION}")
set(WPD_MAJOR_VERSION "${PROJECT_VERSION_MAJOR}")
set(WPD_MINOR_VERSION "${PROJECT_VERSION_MINOR}")
configure_file(libwpd.pc.in "libwpd-${API_VERSION}.pc" @ONLY)
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/libwpd-${API_VERSION}.pc" DESTINATION lib/pkgconfig)
