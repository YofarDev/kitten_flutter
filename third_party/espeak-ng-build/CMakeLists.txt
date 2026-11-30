# Minimal build of the vendored espeak-ng 1.52.0 for kitten_flutter.
#
# Only what the phonemizer needs: text -> IPA through espeak_TextToPhonemes.
# No async/fifo, mbrola, sonic, klatt, speechplayer or pcaudio, no CLI tool,
# no data compilation (the data folder ships separately, see
# third_party/espeak-ng/README.kitten.md).
#
# Used by scripts/build_espeakng_macos.sh (shared lib) and meant to be reused
# for iOS (static, -DBUILD_SHARED_LIBS=OFF), Android and Linux.
cmake_minimum_required(VERSION 3.13)
project(kitten_espeak_ng VERSION 1.52.0 LANGUAGES C)

option(BUILD_SHARED_LIBS "Build a shared library" ON)
set(ESPEAK_NG_SRC "${CMAKE_CURRENT_LIST_DIR}/../espeak-ng"
    CACHE PATH "Vendored espeak-ng source tree")
# espeak-ng keeps the data path in a fixed buffer (160 bytes by default) and
# silently ignores longer paths: app sandbox paths can be long.
set(ESPEAK_N_PATH_HOME 1024 CACHE STRING "Size of espeak-ng's data path buffer")

set(LIB_DIR "${ESPEAK_NG_SRC}/src/libespeak-ng")
set(UCD_DIR "${ESPEAK_NG_SRC}/src/ucd-tools")

include(CheckSymbolExists)
check_symbol_exists(mkstemp "stdlib.h" HAVE_MKSTEMP_SYMBOL)
if(HAVE_MKSTEMP_SYMBOL)
  set(HAVE_MKSTEMP 1)
else()
  set(HAVE_MKSTEMP 0)
endif()

# config.h (same keys as src/libespeak-ng/config.h.in; every optional feature
# is off).
set(CONFIG_DIR "${CMAKE_CURRENT_BINARY_DIR}/include")
file(MAKE_DIRECTORY "${CONFIG_DIR}")
file(WRITE "${CONFIG_DIR}/config.h"
"#define HAVE_MKSTEMP ${HAVE_MKSTEMP}
#define USE_ASYNC 0
#define USE_KLATT 0
#define USE_LIBPCAUDIO 0
#define USE_LIBSONIC 0
#define USE_MBROLA 0
#define USE_SPEECHPLAYER 0
#define PACKAGE_VERSION \"${PROJECT_VERSION}\"
")

add_library(ucd STATIC
  ${UCD_DIR}/src/case.c
  ${UCD_DIR}/src/categories.c
  ${UCD_DIR}/src/ctype.c
  ${UCD_DIR}/src/proplist.c
  ${UCD_DIR}/src/scripts.c
  ${UCD_DIR}/src/tostring.c
)
set_target_properties(ucd PROPERTIES POSITION_INDEPENDENT_CODE ON)
target_include_directories(ucd PUBLIC ${UCD_DIR}/src/include)

set(ESPEAK_SOURCES
  common.c mnemonics.c error.c ieee80.c
  compiledata.c compiledict.c
  dictionary.c encoding.c intonation.c langopts.c numbers.c phoneme.c
  phonemelist.c readclause.c setlengths.c soundicon.c spect.c ssml.c
  synthdata.c synthesize.c tr_languages.c translate.c translateword.c
  voices.c wavegen.c speech.c
  espeak_api.c
)
list(TRANSFORM ESPEAK_SOURCES PREPEND "${LIB_DIR}/")

add_library(espeak-ng ${ESPEAK_SOURCES})
target_include_directories(espeak-ng
  PRIVATE
    "${CONFIG_DIR}"
    "${ESPEAK_NG_SRC}/src/include"
    "${ESPEAK_NG_SRC}/src/include/compat"
)
target_compile_definitions(espeak-ng PRIVATE
  LIBESPEAK_NG_EXPORT=1
  N_PATH_HOME=${ESPEAK_N_PATH_HOME}
  "PATH_ESPEAK_DATA=\"/usr/share/espeak-ng-data\""
)
target_compile_options(espeak-ng PRIVATE -fPIC -fvisibility=hidden -fwrapv -w)
target_link_libraries(espeak-ng PRIVATE ucd)
if(NOT APPLE AND NOT WIN32)
  target_link_libraries(espeak-ng PRIVATE m)
endif()

if(CMAKE_SYSTEM_NAME STREQUAL "iOS")
  # The iOS SDK's <endian.h> is the Carbon one: use <sys/endian.h> (le16toh).
  target_compile_definitions(espeak-ng PRIVATE HAVE_SYS_ENDIAN_H=1)
endif()

if(APPLE AND BUILD_SHARED_LIBS)
  # Loadable from a Flutter macOS app: the dylib sits in
  # <app>/Contents/Frameworks, found through the app's @rpath.
  set_target_properties(espeak-ng PROPERTIES
    INSTALL_NAME_DIR "@rpath"
    BUILD_WITH_INSTALL_RPATH ON
  )
endif()
