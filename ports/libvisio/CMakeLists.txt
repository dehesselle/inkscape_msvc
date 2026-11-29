# Build of libvisio for vcpkg (upstream builds with autotools).
# Sources and flags follow src/lib/Makefile.am, which links every source in
# src/lib (libvisio-internal and VisioDocument.cpp) into the library. The
# tarball has the headers that gperf generates (tokens.h, tokenhash.h). The
# .pc file comes from the upstream template.
cmake_minimum_required(VERSION 3.21)
project(libvisio VERSION 0.1.8 LANGUAGES CXX)

set(API_VERSION "${PROJECT_VERSION_MAJOR}.${PROJECT_VERSION_MINOR}")
find_package(Boost REQUIRED)
find_package(ICU REQUIRED COMPONENTS uc i18n)
find_package(LibXml2 REQUIRED)
find_path(REVENGE_INCLUDE_DIR librevenge/librevenge.h PATH_SUFFIXES librevenge-0.0 REQUIRED)
find_library(REVENGE_LIBRARY revenge-0.0 REQUIRED)

file(GLOB sources CONFIGURE_DEPENDS src/lib/*.cpp)
add_library(visio ${sources})
set_target_properties(visio PROPERTIES OUTPUT_NAME "visio-${API_VERSION}")
target_include_directories(visio PRIVATE inc src/lib "${REVENGE_INCLUDE_DIR}")
target_compile_definitions(visio PRIVATE LIBVISIO_BUILD=1 BOOST_ERROR_CODE_HEADER_ONLY
    BOOST_SPIRIT_USE_PHOENIX_V3 BOOST_SYSTEM_NO_DEPRECATED _CRT_SECURE_NO_WARNINGS)
if(BUILD_SHARED_LIBS)
    # The API header exports with DLL_EXPORT and LIBVISIO_BUILD.
    target_compile_definitions(visio PRIVATE DLL_EXPORT)
endif()
if(MSVC)
    target_compile_options(visio PRIVATE /wd4251 /wd4275 /bigobj)
endif()
target_link_libraries(visio PRIVATE Boost::headers "${REVENGE_LIBRARY}" LibXml2::LibXml2 ICU::i18n ICU::uc)
install(TARGETS visio RUNTIME DESTINATION bin LIBRARY DESTINATION lib ARCHIVE DESTINATION lib)
install(DIRECTORY inc/ DESTINATION "include/libvisio-${API_VERSION}" FILES_MATCHING PATTERN "*.h")

set(prefix "${CMAKE_INSTALL_PREFIX}")
set(exec_prefix "\${prefix}")
set(libdir "\${exec_prefix}/lib")
set(includedir "\${prefix}/include")
set(VERSION "${PROJECT_VERSION}")
set(VSD_MAJOR_VERSION "${PROJECT_VERSION_MAJOR}")
set(VSD_MINOR_VERSION "${PROJECT_VERSION_MINOR}")
configure_file(libvisio.pc.in "libvisio-${API_VERSION}.pc" @ONLY)
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/libvisio-${API_VERSION}.pc" DESTINATION lib/pkgconfig)
