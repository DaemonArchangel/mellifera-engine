#include "tier1/utlbuffer.h"
#include <cstring>
bool check_other_format_tu() {
    return std::strcmp(GetFmtStr<int>(), "%d") == 0 &&
           std::strcmp(GetFmtStr<double>(10, false), "%lf") == 0;
}
