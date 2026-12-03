#include <gtest/gtest.h>
#include "calculator.hpp"

TEST(Calculator, Add) { EXPECT_EQ(calc::add(2, 3), 5); }
TEST(Calculator, Divide) { EXPECT_EQ(calc::divide(10, 2), 5); }
TEST(Calculator, DivideByZeroThrows) {
    EXPECT_THROW(calc::divide(1, 0), std::invalid_argument);
}