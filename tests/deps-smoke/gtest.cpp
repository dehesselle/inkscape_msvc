// GoogleTest, as Inkscape's test suite uses it (gtest_main).
#include <gtest/gtest.h>

TEST(SmokeTest, Arithmetic)
{
    EXPECT_EQ(2 + 2, 4);
}
