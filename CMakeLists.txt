cmake_minimum_required(VERSION 3.23)
project(secureapp VERSION 0.1.3 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

find_package(fmt REQUIRED)
find_package(GTest REQUIRED)

# warnings and hardening , appplied to every target 
add_library(project_options INTERFACE)
target_compile_options(project_options INTERFACE
            -Wall -Wextra -Wpedantic -Wconversion
            -Werror -fstack-protector-strong
            $<$<CONFIG:Release>:-O2 -D_FORTIFY_SOURCE=2>
)

add_library(calc src/calculator.cpp)
target_include_directories(calc PUBLIC include)
target_link_libraries(calc PRIVATE project_options)

add_executable(secureapp src/main.cpp)
target_link_libraries(secureapp PRIVATE calc fmt::fmt project_options)

enable_testing()
add_executable(calc_tests tests/test_calculator.cpp)
target_link_libraries(calc_tests PRIVATE calc GTest::gtest_main project_options)
include(GoogleTest)
gtest_discover_tests(calc_tests)

# Package definition 
include(GNUInstallDirs)
install(TARGETS secureapp RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(DIRECTORY docs/
    DESTINATION {CMAKE_INSTALL_DOCSDIR}
    FILES_MATCHING PATTERN "*md")

set(CPACK_GENERATIR "TGZ")
set(CPACK_PACKAGE_NAME "secureapp")
set(CPACK_PACKAGE_VERSION "${PROJECT_VERSION}")
set(PACK_SYSTEM_NAME "${CMAKE_SYSTEM_NAME}-${CMAKE_SYSTEM_PROCESSOR}")
include(CPack)