ifndef DEVKITPRO
$(error DEVKITPRO must be set)
endif
include $(DEVKITPRO)/libnx/switch_rules
REVISION ?= unknown
ARCH := -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE
CXXFLAGS := -std=c++17 -O2 -g -Wall -Wextra $(ARCH) -D__SWITCH__ -I$(DEVKITPRO)/libnx/include -DXOF_REVISION=\"$(REVISION)\"
LDFLAGS := $(ARCH) -specs=$(DEVKITPRO)/libnx/switch.specs -L$(DEVKITPRO)/libnx/lib -Wl,-Map,mellifera-engine-services-probe.map
SUPPORT := horizon_thread_services static_symbols utc_time module_registry source_module_adapter
.PHONY: all clean
all: mellifera-engine-services-probe.nro
main.o: main.cpp ../platform/atomic_ops.hpp
	$(CXX) $(CXXFLAGS) -c $< -o $@
%.o: ../platform/%.cpp
	$(CXX) $(CXXFLAGS) -c $< -o $@
mellifera-engine-services-probe.elf: main.o $(addsuffix .o,$(SUPPORT))
	$(CXX) $(LDFLAGS) $^ -lnx -o $@
mellifera-engine-services-probe.nro: mellifera-engine-services-probe.elf
	elf2nro $< $@
clean:
	rm -f *.o *.elf *.nro *.map
