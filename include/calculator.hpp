#pragma once
#include <stdexcept>

namespace calc {
int add(int a, int b);
int divide(int a, int b);  // throws std::invalid_argument on b == 0
}  // namespace calc