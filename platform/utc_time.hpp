#pragma once
#include <ctime>
namespace xof {
// UTC conversion with normalized fields, independent of local TZ.
std::time_t utc_time(std::tm* value);
}
