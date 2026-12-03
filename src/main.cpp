#include <fmt/core.h>
#include "calculator.hpp"

int main() {
    fmt::print("2 + 3 = {}\n", calc::add(2, 3));
    fmt::print("10 / 2 = {}\n", calc::divide(10, 2));
    return 0;
}