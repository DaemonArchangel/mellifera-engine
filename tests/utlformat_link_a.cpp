#include "tier1/utlbuffer.h"
#include <cstring>
extern bool check_other_format_tu();
int main() {
    return std::strcmp(GetFmtStr<int>(), "%d") == 0 &&
           std::strcmp(GetFmtStr<uint>(16), "%x") == 0 &&
           check_other_format_tu() ? 0 : 1;
}
