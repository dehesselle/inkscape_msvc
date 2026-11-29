# Build of libcdr for vcpkg (upstream builds with autotools).
# Sources and flags follow src/lib/Makefile.am, which links every source in
# src/lib (libcdr-internal, CDRDocument.cpp and CMXDocument.cpp) into the
# library. The .pc file comes from the upstream template.
cmake_minimum_required(VERSION 3.21)
project(libcdr VERSION 0.1.8 LANGUAGES CXX)

set(API_VERSION "${PROJECT_VERSION_MAJOR}.${PROJECT_VERSION_MINOR}")
find_package(Boost REQUIRED)
find_package(ICU REQUIRED COMPONENTS uc i18n)
find_package(ZLIB REQUIRED)
find_path(LCMS2_INCLUDE_DIR lcms2.h REQUIRED)
find_library(LCMS2_LIBRARY lcms2 REQUIRED)
find_path(REVENGE_INCLUDE_DIR librevenge/librevenge.h PATH_SUFFIXES librevenge-0.0 REQUIRED)
find_library(REVENGE_LIBRARY revenge-0.0 REQUIRED)

file(GLOB sources CONFIGURE_DEPENDS src/lib/*.cpp)
add_library(cdr ${sources})
set_target_properties(cdr PROPERTIES OUTPUT_NAME "cdr-${API_VERSION}")
target_include_directories(cdr PRIVATE inc src/lib "${REVENGE_INCLUDE_DIR}" "${LCMS2_INCLUDE_DIR}")
target_compile_definitions(cdr PRIVATE LIBCDR_BUILD=1 BOOST_ERROR_CODE_HEADER_ONLY
    BOOST_SYSTEM_NO_DEPRECATED _CRT_SECURE_NO_WARNINGS)
if(BUILD_SHARED_LIBS)
    # The API header exports with DLL_EXPORT and LIBCDR_BUILD.
    target_compile_definitions(cdr PRIVATE DLL_EXPORT)
endif()
if(MSVC)
    target_compile_options(cdr PRIVATE /wd4251 /wd4275 /bigobj)
endif()
target_link_libraries(cdr PRIVATE Boost::headers "${REVENGE_LIBRARY}" "${LCMS2_LIBRARY}" ZLIB::ZLIB ICU::i18n ICU::uc)
install(TARGETS cdr RUNTIME DESTINATION bin LIBRARY DESTINATION lib ARCHIVE DESTINATION lib)
install(DIRECTORY inc/ DESTINATION "include/libcdr-${API_VERSION}" FILES_MATCHING PATTERN "*.h")

set(prefix "${CMAKE_INSTALL_PREFIX}")
set(exec_prefix "\${prefix}")
set(libdir "\${exec_prefix}/lib")
set(includedir "\${prefix}/include")
set(VERSION "${PROJECT_VERSION}")
set(CDR_MAJOR_VERSION "${PROJECT_VERSION_MAJOR}")
set(CDR_MINOR_VERSION "${PROJECT_VERSION_MINOR}")
configure_file(libcdr.pc.in "libcdr-${API_VERSION}.pc" @ONLY)
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/libcdr-${API_VERSION}.pc" DESTINATION lib/pkgconfig)
