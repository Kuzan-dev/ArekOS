cmake_minimum_required(VERSION 3.16)
project(vitrum-telefono-app LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 REQUIRED COMPONENTS Widgets Network)

add_executable(vitrum-telefono-app main.cpp)
if(EXISTS "/tmp/ffheaders/usr/include/ffmpeg")
    target_include_directories(vitrum-telefono-app PRIVATE /tmp/ffheaders/usr/include/ffmpeg)
elseif(EXISTS "/usr/include/ffmpeg")
    target_include_directories(vitrum-telefono-app PRIVATE /usr/include/ffmpeg)
endif()

find_library(AVCODEC_LIB NAMES avcodec libavcodec.so.62 libavcodec.so.61 HINTS /lib64 /usr/lib64)
find_library(AVUTIL_LIB NAMES avutil libavutil.so.60 libavutil.so.59 HINTS /lib64 /usr/lib64)
find_library(SWSCALE_LIB NAMES swscale libswscale.so.9 libswscale.so.8 HINTS /lib64 /usr/lib64)

target_link_libraries(vitrum-telefono-app PRIVATE Qt6::Widgets Qt6::Network ${AVCODEC_LIB} ${AVUTIL_LIB} ${SWSCALE_LIB})
