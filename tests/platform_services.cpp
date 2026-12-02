#include "../platform/static_symbols.hpp"
#include "../platform/utc_time.hpp"
#include <cassert>
#include <cerrno>
#include <cstdio>
int main() {
    namespace s=xof::static_symbols;
    int a=1,b=2;
    assert(s::add("one","same",&a) && s::add("two","same",&b));
    assert(!s::add("one","same",&b) && !s::add(nullptr,"bad",&a));
    assert(s::lookup("one","same",nullptr)==&a && s::lookup("two","same",nullptr)==&b);
    assert(s::lookup("missing","same",&a)==&a && !s::lookup("one","missing",nullptr));
    for(int year=1899;year<=2401;year+=7)
      for(int month=-2;month<=14;++month) {
        std::tm v{}; v.tm_year=year-1900; v.tm_mon=month; v.tm_mday=29; v.tm_hour=25;
        auto expected=v; auto t=timegm(&expected);
        assert(xof::utc_time(&v)==t);
        assert(v.tm_year==expected.tm_year && v.tm_mon==expected.tm_mon &&
               v.tm_mday==expected.tm_mday && v.tm_hour==expected.tm_hour &&
               v.tm_wday==expected.tm_wday && v.tm_yday==expected.tm_yday && v.tm_isdst==0);
      }
    std::tm epoch{}; epoch.tm_year=70; epoch.tm_mday=1;
    assert(xof::utc_time(&epoch)==0);
    errno=0; assert(xof::utc_time(nullptr)==-1 && errno==EINVAL);
    std::puts("PASS: static symbols and normalized UTC conversion");
}
