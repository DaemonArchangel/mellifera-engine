#include "utc_time.hpp"
#include <cerrno>
#include <cstdint>
#include <limits>
namespace xof {
namespace {
using I = std::int64_t;
I floor_div(I a, I b) { I q=a/b; return q-((a%b)<0); }
// Gregorian year start relative to Unix epoch; works for negative years.
I days_before_year(I y) {
    I p=y-1;
    return 365*p+floor_div(p,4)-floor_div(p,100)+floor_div(p,400)-719162;
}
bool leap(I y) { return y%4==0 && (y%100!=0 || y%400==0); }
}
std::time_t utc_time(std::tm* value) {
    if (!value) { errno=EINVAL; return static_cast<std::time_t>(-1); }
    I year=I(value->tm_year)+1900+floor_div(value->tm_mon,12);
    I month=I(value->tm_mon)-12*floor_div(value->tm_mon,12);
    static const int starts[]={0,31,59,90,120,151,181,212,243,273,304,334};
    I days=days_before_year(year)+starts[month]+(month>=2 && leap(year))+I(value->tm_mday)-1;
    I seconds=days*86400+I(value->tm_hour)*3600+I(value->tm_min)*60+value->tm_sec;
    static_assert(std::numeric_limits<std::time_t>::is_signed,"signed time_t required");
    if (seconds < std::numeric_limits<std::time_t>::min() ||
        seconds > std::numeric_limits<std::time_t>::max()) {
        errno=EOVERFLOW; return static_cast<std::time_t>(-1);
    }
    auto result=static_cast<std::time_t>(seconds);
    std::tm normalized{};
    if (!gmtime_r(&result,&normalized)) { errno=EOVERFLOW; return static_cast<std::time_t>(-1); }
    *value=normalized;
    return result;
}
}
