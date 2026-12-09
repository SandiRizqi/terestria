# Mesin Phone RTK: RTKLIB demo5 (rtklib/, vendor tanpa perubahan) + JNI.
cmake_minimum_required(VERSION 3.18)
project(rtkengine C)

file(GLOB RTKLIB_SRC CONFIGURE_DEPENDS rtklib/*.c rtklib/rcv/*.c)

add_library(rtkengine SHARED rtk_engine.c ${RTKLIB_SRC})
set_property(TARGET rtkengine PROPERTY C_STANDARD 99)
target_include_directories(rtkengine PRIVATE rtklib)
# Opsi build sama dengan CMakeLists RTKLIB (tanpa TRACE: tak ada file log).
target_compile_definitions(rtkengine PRIVATE
    ENAGLO ENAQZS ENACMP ENAGAL ENAIRN NFREQ=3 NEXOBS=3 SVR_REUSEADDR)
# Peringatan kode vendor tidak relevan untuk app.
target_compile_options(rtkengine PRIVATE -w -O2 -ffunction-sections -fdata-sections)
# Halaman memori 16 KB (Android 15+, wajib Play Store): NDK r27 masih default 4 KB.
target_link_options(rtkengine PRIVATE -Wl,--gc-sections -Wl,-z,max-page-size=16384)
target_link_libraries(rtkengine m log)
