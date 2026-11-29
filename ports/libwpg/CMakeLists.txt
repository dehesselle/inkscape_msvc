# Build of libwpg for vcpkg (upstream builds with autotools).
# Sources and flags follow src/lib/Makefile.am (every source in src/lib);
# the .pc file comes from the upstream template.
cmake_minimum_required(VERSION 3.21)
project(libwpg VERSION 0.3.4 LANGUAGES CXX)

set(API_VERSION "${PROJECT_VERSION_MAJOR}.${PROJECT_VERSION_MINOR}")
find_package(Boost REQUIRED)
find_path(REVENGE_INCLUDE_DIR librevenge/librevenge.h PATH_SUFFIXES librevenge-0.0 REQUIRED)
find_library(REVENGE_LIBRARY revenge-0.0 REQUIRED)
find_path(WPD_INCLUDE_DIR libwpd/libwpd.h PATH_SUFFIXES libwpd-0.10 REQUIRED)
find_library(WPD_LIBRARY wpd-0.10 REQUIRED)

file(GLOB sources CONFIGURE_DEPENDS src/lib/*.cpp)
add_library(wpg ${sources})
set_target_properties(wpg PROPERTIES OUTPUT_NAME "wpg-${API_VERSION}")
target_include_directories(wpg PRIVATE inc src/lib "${REVENGE_INCLUDE_DIR}" "${WPD_INCLUDE_DIR}")
target_compile_definitions(wpg PRIVATE LIBWPG_BUILD=1 _CRT_SECURE_NO_WARNINGS)
if(BUILD_SHARED_LIBS)
    # The API header exports with DLL_EXPORT and LIBWPG_BUILD.
    target_compile_definitions(wpg PRIVATE DLL_EXPORT)
endif()
if(MSVC)
    target_compile_options(wpg PRIVATE /wd4251 /wd4275)
endif()
target_link_libraries(wpg PRIVATE Boost::headers "${WPD_LIBRARY}" "${REVENGE_LIBRARY}")
install(TARGETS wpg RUNTIME DESTINATION bin LIBRARY DESTINATION lib ARCHIVE DESTINATION lib)
install(DIRECTORY inc/ DESTINATION "include/libwpg-${API_VERSION}" FILES_MATCHING PATTERN "*.h")

set(prefix "${CMAKE_INSTALL_PREFIX}")
set(exec_prefix "\${prefix}")
set(libdir "\${exec_prefix}/lib")
set(includedir "\${prefix}/include")
set(VERSION "${PROJECT_VERSION}")
set(WPG_MAJOR_VERSION "${PROJECT_VERSION_MAJOR}")
set(WPG_MINOR_VERSION "${PROJECT_VERSION_MINOR}")
configure_file(libwpg.pc.in "libwpg-${API_VERSION}.pc" @ONLY)
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/libwpg-${API_VERSION}.pc" DESTINATION lib/pkgconfig)
