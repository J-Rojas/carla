#[[

  Copyright (c) 2025 Computer Vision Center (CVC) at the Universitat Autonoma
  de Barcelona (UAB).
  
  This work is licensed under the terms of the MIT license.
  For a copy, see <https://opensource.org/licenses/MIT>.

]]

include (FetchContent)

set (CARLA_DEPENDENCIES_PENDING)

macro (carla_git_dependency_add NAME TAG ARCHIVE_URL GIT_URL)
  carla_message ("Cloning ${NAME}...")
  FetchContent_Declare (
    ${NAME}
    GIT_REPOSITORY ${GIT_URL}
    GIT_TAG ${TAG}
    GIT_SUBMODULES_RECURSE ON
    GIT_SHALLOW ON
    GIT_PROGRESS ON
    EXCLUDE_FROM_ALL SYSTEM OVERRIDE_FIND_PACKAGE
    ${ARGN}
  )
  list (APPEND CARLA_DEPENDENCIES_PENDING ${NAME})
endmacro ()

macro (carla_download_dependency_add NAME TAG ARCHIVE_URL GIT_URL)
  carla_message ("Downloading ${NAME}...")
  FetchContent_Declare (
    ${NAME}
    URL ${ARCHIVE_URL}
    EXCLUDE_FROM_ALL SYSTEM OVERRIDE_FIND_PACKAGE
    ${ARGN}
  )
  list (APPEND CARLA_DEPENDENCIES_PENDING ${NAME})
endmacro ()

macro (carla_dependency_add NAME TAG ARCHIVE_URL GIT_URL)
  if (PREFER_CLONE)
    carla_git_dependency_add (${NAME} ${TAG} ${ARCHIVE_URL} ${GIT_URL} ${ARGN})
  else ()
    carla_download_dependency_add (${NAME} ${TAG} ${ARCHIVE_URL} ${GIT_URL} ${ARGN})
  endif ()
endmacro ()

macro (carla_dependencies_make_available)
  FetchContent_MakeAvailable (
    ${CARLA_DEPENDENCIES_PENDING})
  set (CARLA_DEPENDENCIES_PENDING)
endmacro ()

macro (carla_dependency_option NAME VALUE)
  set (${NAME} ${VALUE} CACHE INTERNAL "")
endmacro ()



# ==== SQLITE3 ====

set (THREADS_PREFER_PTHREAD_FLAG ON)
find_package (Threads REQUIRED)

string (REPLACE "." "" CARLA_SQLITE_TAG ${CARLA_SQLITE_VERSION})

carla_message ("Downloading sqlite3...")
FetchContent_Declare (
  sqlite3
  URL https://www.sqlite.org/${CARLA_SQLITE_RELEASE_YEAR}/sqlite-amalgamation-${CARLA_SQLITE_TAG}.zip
  SYSTEM OVERRIDE_FIND_PACKAGE EXCLUDE_FROM_ALL
)
FetchContent_MakeAvailable (sqlite3)

add_library (
  libsqlite3 STATIC
  ${sqlite3_SOURCE_DIR}/sqlite3.h
  ${sqlite3_SOURCE_DIR}/sqlite3.c
)

add_executable (
  sqlite3
  ${sqlite3_SOURCE_DIR}/shell.c
)

if (LINUX)
  target_link_libraries (libsqlite3 PRIVATE ${CMAKE_DL_LIBS})
  target_link_libraries (libsqlite3 PRIVATE Threads::Threads)
  find_library (STD_MATH_LIB m)
  target_link_libraries (libsqlite3 PRIVATE ${STD_MATH_LIB})
endif ()

target_link_libraries (
  sqlite3 PRIVATE
  libsqlite3
)



# ==== ZLIB ====
# Allow using system-installed zlib when requested. Otherwise fall back to FetchContent.
carla_dependency_option (ZLIB_BUILD_EXAMPLES OFF)
if (CARLA_USE_SYSTEM_ZLIB)
  find_package (ZLIB REQUIRED)

  # Resolve a concrete library path. Prefer plain variables provided by the
  # Find module; otherwise try to read IMPORTED_LOCATION_RELEASE/DEBUG from
  # an imported target. We need a concrete file path because scikit-build's
  # isolated configure runs expect tangible library locations.
  if (DEFINED ZLIB_LIBRARIES AND ZLIB_LIBRARIES)
    set (_ZLIB_LIB "${ZLIB_LIBRARIES}")
  else ()
    if (TARGET ZLIB::ZLIB)
      get_target_property(_zlib_loc_rel ZLIB::ZLIB IMPORTED_LOCATION_RELEASE)
      get_target_property(_zlib_loc_dbg ZLIB::ZLIB IMPORTED_LOCATION_DEBUG)
      if (DEFINED _zlib_loc_rel AND _zlib_loc_rel)
        set (_ZLIB_LIB "${_zlib_loc_rel}")
      elseif (DEFINED _zlib_loc_dbg AND _zlib_loc_dbg)
        set (_ZLIB_LIB "${_zlib_loc_dbg}")
      endif ()
    endif ()
  endif ()

  if (NOT _ZLIB_LIB)
    carla_error ("CARLA_USE_SYSTEM_ZLIB is ON but CMake did not provide a usable zlib library path.")
  endif ()

  if (DEFINED ZLIB_INCLUDE_DIRS)
    set (_ZLIB_INCLUDES "${ZLIB_INCLUDE_DIRS}")
  elseif (DEFINED ZLIB_INCLUDE_DIR)
    set (_ZLIB_INCLUDES "${ZLIB_INCLUDE_DIR}")
  else ()
    set (_ZLIB_INCLUDES "")
  endif ()

  # Export a compatibility imported target used across the project.
  add_library (zlibstatic UNKNOWN IMPORTED)
  set_target_properties (zlibstatic PROPERTIES IMPORTED_LOCATION "${_ZLIB_LIB}")
  if (_ZLIB_INCLUDES)
    set_target_properties (zlibstatic PROPERTIES INTERFACE_INCLUDE_DIRECTORIES "${_ZLIB_INCLUDES}")
  endif ()

  # Also create a canonical ZLIB::ZLIB alias if it doesn't already exist.
  if (NOT TARGET ZLIB::ZLIB)
    add_library (ZLIB::ZLIB UNKNOWN IMPORTED)
    set_target_properties (ZLIB::ZLIB PROPERTIES IMPORTED_LOCATION "${_ZLIB_LIB}")
    if (_ZLIB_INCLUDES)
      set_target_properties (ZLIB::ZLIB PROPERTIES INTERFACE_INCLUDE_DIRECTORIES "${_ZLIB_INCLUDES}")
    endif ()
  endif ()

  # Cache concrete variables for downstream/configured tools.
  set (ZLIB_LIBRARY "${_ZLIB_LIB}" CACHE INTERNAL "")
  set (ZLIB_INCLUDE_DIRS "${_ZLIB_INCLUDES}" CACHE INTERNAL "")
  set (ZLIB_LIBRARIES "${_ZLIB_LIB}" CACHE INTERNAL "")
else ()
  carla_dependency_add (
    zlib
    ${CARLA_ZLIB_TAG}
    https://github.com/madler/zlib/archive/refs/tags/${CARLA_ZLIB_TAG}.zip
    https://github.com/madler/zlib.git
  )
  carla_dependencies_make_available ()
  include_directories (
    ${zlib_SOURCE_DIR}
    ${zlib_BINARY_DIR}
  ) # @TODO HACK

  if (WIN32)
    carla_dependency_option (ZLIB_LIBRARY ${zlib_BINARY_DIR}/zlibstatic${CARLA_DEBUG_AFFIX}.lib)
  else ()
    carla_dependency_option (ZLIB_LIBRARY ${zlib_BINARY_DIR}/libz.a)
  endif ()
  carla_dependency_option (ZLIB_INCLUDE_DIRS ${zlib_SOURCE_DIR} ${zlib_BINARY_DIR})
  carla_dependency_option (ZLIB_LIBRARIES ${ZLIB_LIBRARY})
endif()


# ==== LIBPNG ====
# Prefer system libpng when requested; otherwise fetch & build vendored libpng.
carla_dependency_option (PNG_SHARED OFF)
carla_dependency_option (PNG_STATIC ON)
if (APPLE)
  carla_dependency_option (PNG_FRAMEWORK OFF)
endif ()
carla_dependency_option (PNG_TESTS OFF)
carla_dependency_option (PNG_TOOLS OFF)
carla_dependency_option (PNG_DEBUG OFF)
carla_dependency_option (PNG_HARDWARE_OPTIMIZATIONS ON)

if (CARLA_USE_SYSTEM_LIBPNG)
  # Try package config / FindPNG first
  find_package (PNG)

  # Resolve a concrete library path, preferring plain variables exposed by
  # FindPNG/pkconfig. If none are present, try to extract an IMPORTED_LOCATION
  # from PNG::PNG. We require a concrete path for cache persistence.
  if (DEFINED PNG_LIBRARY AND PNG_LIBRARY)
    set (_PNG_LIB "${PNG_LIBRARY}")
  else ()
    if (TARGET PNG::PNG)
      get_target_property(_png_loc_rel PNG::PNG IMPORTED_LOCATION_RELEASE)
      get_target_property(_png_loc_dbg PNG::PNG IMPORTED_LOCATION_DEBUG)
      if (DEFINED _png_loc_rel AND _png_loc_rel)
        set (_PNG_LIB "${_png_loc_rel}")
      elseif (DEFINED _png_loc_dbg AND _png_loc_dbg)
        set (_PNG_LIB "${_png_loc_dbg}")
      endif ()
    endif ()
  endif ()

  if (NOT _PNG_LIB)
    carla_error ("CARLA_USE_SYSTEM_LIBPNG is ON but CMake did not provide a usable libpng path.")
  endif ()

  if (DEFINED PNG_INCLUDE_DIR)
    set (_PNG_INCLUDES "${PNG_INCLUDE_DIR}")
  else ()
    set (_PNG_INCLUDES "")
  endif ()

  add_library (png_static UNKNOWN IMPORTED)
  set_target_properties (png_static PROPERTIES IMPORTED_LOCATION "${_PNG_LIB}")
  if (_PNG_INCLUDES)
    set_target_properties (png_static PROPERTIES INTERFACE_INCLUDE_DIRECTORIES "${_PNG_INCLUDES}")
    set (libpng_SOURCE_DIR "${_PNG_INCLUDES}")
  else ()
    set_target_properties (png_static PROPERTIES INTERFACE_INCLUDE_DIRECTORIES "${CMAKE_CURRENT_LIST_DIR}")
    set (libpng_SOURCE_DIR "${CMAKE_CURRENT_LIST_DIR}")
  endif ()
  get_filename_component (_png_lib_dir "${_PNG_LIB}" DIRECTORY)
  set (libpng_BINARY_DIR "${_png_lib_dir}")

  if (NOT TARGET PNG::PNG)
    add_library (PNG::PNG UNKNOWN IMPORTED)
    set_target_properties (PNG::PNG PROPERTIES IMPORTED_LOCATION "${_PNG_LIB}")
    if (_PNG_INCLUDES)
      set_target_properties (PNG::PNG PROPERTIES INTERFACE_INCLUDE_DIRECTORIES "${_PNG_INCLUDES}")
    endif ()
  endif ()

  set (PNG_LIBRARY "${_PNG_LIB}" CACHE INTERNAL "")
  set (PNG_INCLUDE_DIR "${_PNG_INCLUDES}" CACHE INTERNAL "")
  set (libpng_SOURCE_DIR "${libpng_SOURCE_DIR}" CACHE INTERNAL "")
  set (libpng_BINARY_DIR "${libpng_BINARY_DIR}" CACHE INTERNAL "")
else ()
  carla_dependency_add (
    libpng
    ${CARLA_LIBPNG_TAG}
    https://github.com/pnggroup/libpng/archive/refs/tags/${CARLA_LIBPNG_TAG}.zip
    https://github.com/pnggroup/libpng.git
  )
  carla_dependencies_make_available ()
  include_directories (
    ${libpng_SOURCE_DIR}
    ${libpng_BINARY_DIR}
  ) # @TODO HACK
endif ()



# ==== BOOST ====
set (
  BOOST_INCLUDED_PROJECTS
  asio
  iterator
  python
  date_time
  geometry
  container
  variant2
  gil
)
set (
  BOOST_EXCLUDED_PROJECTS
  # filesystem # <- Boost.GIL links with Boost.filesystem, so we can't remove the dependency yet.
)
carla_dependency_option (BOOST_INCLUDE_LIBRARIES "${BOOST_INCLUDED_PROJECTS}")
carla_dependency_option (BOOST_EXCLUDE_LIBRARIES "${BOOST_EXCLUDED_PROJECTS}")
carla_dependency_option (BOOST_ENABLE_PYTHON ${BUILD_PYTHON_API})
carla_dependency_option (BOOST_ENABLE_MPI OFF)
carla_dependency_option (BOOST_LOCALE_WITH_ICU OFF)
carla_dependency_option (BOOST_LOCALE_WITH_ICONV OFF)
carla_dependency_option (BOOST_GIL_BUILD_EXAMPLES OFF)
carla_dependency_option (BOOST_GIL_BUILD_HEADER_TESTS OFF)
carla_dependency_add(
  boost
  ${CARLA_BOOST_TAG}
  https://github.com/boostorg/boost/releases/download/${CARLA_BOOST_TAG}/${CARLA_BOOST_TAG}.zip
  https://github.com/boostorg/boost.git
)



# ==== EIGEN ====
carla_dependency_option (EIGEN_BUILD_PKGCONFIG OFF)
carla_dependency_option (BUILD_TESTING OFF)
carla_dependency_option (EIGEN_BUILD_DOC OFF)
carla_dependency_add (
  eigen
  ${CARLA_EIGEN_TAG}
  https://gitlab.com/libeigen/eigen/-/archive/${CARLA_EIGEN_TAG}/eigen-${CARLA_EIGEN_TAG}.tar.gz
  https://gitlab.com/libeigen/eigen.git
)



# ==== RPCLIB ====
carla_dependency_option (RPCLIB_BUILD_TESTS OFF)
carla_dependency_option (RPCLIB_GENERATE_COMPDB OFF)
carla_dependency_option (RPCLIB_BUILD_EXAMPLES OFF)
carla_dependency_option (RPCLIB_ENABLE_LOGGING OFF)
carla_dependency_option (RPCLIB_ENABLE_COVERAGE OFF)
carla_dependency_add (
  rpclib
  ${CARLA_RPCLIB_TAG}
  https://github.com/carla-simulator/rpclib/archive/refs/heads/${CARLA_RPCLIB_TAG}.zip
  https://github.com/carla-simulator/rpclib.git
)



# ==== RECAST ====
carla_dependency_option (RECASTNAVIGATION_BUILDER ON)
carla_dependency_add (
  recastnavigation
  ${CARLA_RECAST_TAG}
  https://github.com/carla-simulator/recastnavigation/archive/refs/heads/${CARLA_RECAST_TAG}.zip
  https://github.com/carla-simulator/recastnavigation.git
)



if (ENABLE_OSM2ODR)
  # ==== PROJ ====
  carla_dependency_option (BUILD_TESTING OFF)
  carla_dependency_option (ENABLE_TIFF OFF)
  carla_dependency_option (ENABLE_CURL OFF)
  carla_dependency_add (
    proj
    ${CARLA_PROJ_TAG}
    https://github.com/OSGeo/PROJ/archive/refs/tags/${CARLA_PROJ_TAG}.zip
    https://github.com/OSGeo/PROJ.git
  )
endif ()



if (ENABLE_OSM2ODR)
  # ==== XERCESC ====
  carla_dependency_add (
    xercesc
    ${CARLA_XERCESC_TAG}
    https://github.com/apache/xerces-c/archive/refs/tags/${CARLA_XERCESC_TAG}.zip
    https://github.com/apache/xerces-c.git
  )
endif ()



if (BUILD_OSM_WORLD_RENDERER)
  # ==== LUNASVG ====
  carla_dependency_add (
    lunasvg
    ${CARLA_LUNASVG_TAG}
    https://github.com/sammycage/lunasvg/archive/refs/tags/${CARLA_LUNASVG_TAG}.zip
    https://github.com/sammycage/lunasvg.git
  )

  # ==== LIBOSMSCOUT ====
  carla_dependency_add (
    libosmscout
    ${CARLA_LIBOSMSCOUT_TAG}
    https://github.com/Framstag/libosmscout/archive/refs/tags/${CARLA_LIBOSMSCOUT_TAG}.zip
    https://github.com/Framstag/libosmscout.git
  )
endif ()



if (BUILD_CARLA_UNREAL AND ENABLE_STREETMAP)
  # ==== STREETMAP ====
  carla_dependency_add (
    StreetMap
    ${CARLA_STREETMAP_TAG}
    https://github.com/carla-simulator/StreetMap/archive/refs/heads/${CARLA_STREETMAP_TAG}.zip
    https://github.com/carla-simulator/StreetMap.git
    SOURCE_DIR ${CARLA_WORKSPACE_PATH}/Unreal/CarlaUnreal/Plugins/StreetMap
  )
endif ()

carla_dependencies_make_available ()
