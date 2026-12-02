#include "static_symbols.hpp"
#include <cstring>
#include <cstddef>
namespace xof {
namespace static_symbols {
namespace {
struct Entry { const char* library; const char* symbol; void* address; };
Entry entries[128]{};
std::size_t count = 0;
bool valid(const char* s) { return s && *s; }
}
bool add(const char* library, const char* symbol, void* address) {
    if (!valid(library) || !valid(symbol) || !address || count == 128) return false;
    for (std::size_t i=0; i<count; ++i)
        if (!std::strcmp(library,entries[i].library) && !std::strcmp(symbol,entries[i].symbol))
            return false;
    entries[count++] = {library,symbol,address};
    return true;
}
void* lookup(const char* library, const char* symbol, void* fallback) {
    if (valid(library) && valid(symbol))
        for (std::size_t i=0; i<count; ++i)
            if (!std::strcmp(library,entries[i].library) && !std::strcmp(symbol,entries[i].symbol))
                return entries[i].address;
    return fallback;
}
}
}
