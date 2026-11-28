cmake_minimum_required(VERSION 3.24)
project(deps_smoke C)

# Links the dependencies the way Inkscape finds them: pkg-config modules plus
# CMake's FindIconv and FindIntl.
find_package(PkgConfig REQUIRED)
pkg_check_modules(DEPS REQUIRED IMPORTED_TARGET
    zlib bzip2 libbrotlidec libpng libjpeg libtiff-4 freetype2 expat
    libpcre2-8 libffi libxml-2.0 libxslt libexslt icu-uc icu-i18n)
find_package(Iconv REQUIRED)
find_package(Intl REQUIRED)

add_executable(deps_smoke base.c)
target_link_libraries(deps_smoke PRIVATE PkgConfig::DEPS Iconv::Iconv Intl::Intl)
