# Build of librevenge for vcpkg (upstream builds with autotools).
# Sources and flags follow src/lib/Makefile.am; the .pc files come from the
# upstream templates.
cmake_minimum_required(VERSION 3.21)
project(librevenge VERSION 0.0.5 LANGUAGES CXX)

set(API_VERSION "${PROJECT_VERSION_MAJOR}.${PROJECT_VERSION_MINOR}")
find_package(Boost REQUIRED)
find_package(ZLIB REQUIRED)

set(LIB "${CMAKE_CURRENT_SOURCE_DIR}/src/lib")

function(add_revenge_library name build_define)
    add_library(${name} ${ARGN})
    set_target_properties(${name} PROPERTIES OUTPUT_NAME "${name}-${API_VERSION}")
    target_include_directories(${name} PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}/inc")
    target_compile_definitions(${name} PRIVATE ${build_define} BOOST_ERROR_CODE_HEADER_ONLY _CRT_SECURE_NO_WARNINGS)
    if(BUILD_SHARED_LIBS)
        # The API headers export with DLL_EXPORT and <LIB>_BUILD.
        target_compile_definitions(${name} PRIVATE DLL_EXPORT)
    endif()
    if(MSVC)
        target_compile_options(${name} PRIVATE /wd4251 /wd4275)
    endif()
    target_link_libraries(${name} PRIVATE Boost::headers)
    install(TARGETS ${name} RUNTIME DESTINATION bin LIBRARY DESTINATION lib ARCHIVE DESTINATION lib)
endfunction()

add_revenge_library(revenge LIBREVENGE_BUILD
    ${LIB}/RVNGBinaryData.cpp
    ${LIB}/RVNGMemoryStream.cpp
    ${LIB}/RVNGProperty.cpp
    ${LIB}/RVNGPropertyList.cpp
    ${LIB}/RVNGPropertyListVector.cpp
    ${LIB}/RVNGString.cpp
    ${LIB}/RVNGStringVector.cpp
    ${LIB}/RVNGSVGDrawingGenerator.cpp
)

add_revenge_library(revenge-generators LIBREVENGE_GENERATORS_BUILD
    ${LIB}/RVNGCSVSpreadsheetGenerator.cpp
    ${LIB}/RVNGHTMLTextGenerator.cpp
    ${LIB}/RVNGHTMLTextTextStyle.cpp
    ${LIB}/RVNGHTMLTextTableStyle.cpp
    ${LIB}/RVNGRawGeneratorBase.cpp
    ${LIB}/RVNGRawDrawingGenerator.cpp
    ${LIB}/RVNGRawPresentationGenerator.cpp
    ${LIB}/RVNGRawSpreadsheetGenerator.cpp
    ${LIB}/RVNGRawTextGenerator.cpp
    ${LIB}/RVNGSVGPresentationGenerator.cpp
    ${LIB}/RVNGTextDrawingGenerator.cpp
    ${LIB}/RVNGTextPresentationGenerator.cpp
    ${LIB}/RVNGTextSpreadsheetGenerator.cpp
    ${LIB}/RVNGTextTextGenerator.cpp
    ${LIB}/RVNGDummyDrawingGenerator.cpp
    ${LIB}/RVNGDummyPresentationGenerator.cpp
    ${LIB}/RVNGDummySpreadsheetGenerator.cpp
    ${LIB}/RVNGDummyTextGenerator.cpp
)
target_link_libraries(revenge-generators PUBLIC revenge)

add_revenge_library(revenge-stream LIBREVENGE_STREAM_BUILD
    ${LIB}/RVNGStreamImplementation.cpp
    ${LIB}/RVNGDirectoryStream.cpp
    ${LIB}/RVNGOLEStream.cpp
    ${LIB}/RVNGZipStream.cpp
)
target_link_libraries(revenge-stream PUBLIC revenge PRIVATE ZLIB::ZLIB)

install(DIRECTORY inc/ DESTINATION "include/librevenge-${API_VERSION}" FILES_MATCHING PATTERN "*.h")

set(prefix "${CMAKE_INSTALL_PREFIX}")
set(exec_prefix "\${prefix}")
set(libdir "\${exec_prefix}/lib")
set(includedir "\${prefix}/include")
set(VERSION "${PROJECT_VERSION}")
set(RVNG_MAJOR_VERSION "${PROJECT_VERSION_MAJOR}")
set(RVNG_MINOR_VERSION "${PROJECT_VERSION_MINOR}")
foreach(pc IN ITEMS librevenge librevenge-generators librevenge-stream)
    configure_file("${pc}.pc.in" "${pc}-${API_VERSION}.pc" @ONLY)
    install(FILES "${CMAKE_CURRENT_BINARY_DIR}/${pc}-${API_VERSION}.pc" DESTINATION lib/pkgconfig)
endforeach()
