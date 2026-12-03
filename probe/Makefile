ifndef DEVKITPRO
$(error DEVKITPRO must be set)
endif
include $(DEVKITPRO)/libnx/switch_rules
REVISION ?= unknown
ARCH := -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE
CFLAGS := -O2 -g -Wall -Wextra -ffunction-sections -fdata-sections $(ARCH) -D__SWITCH__ -I$(DEVKITPRO)/libnx/include -DXOF_REVISION=\"$(REVISION)\"
LDFLAGS := $(ARCH) -specs=$(DEVKITPRO)/libnx/switch.specs -Wl,-Map,mellifera-engine-probe.map -L$(DEVKITPRO)/libnx/lib
.PHONY: all clean
all: mellifera-engine-probe.nro
mellifera-engine-probe.o: main.c
	$(CC) $(CFLAGS) -c $< -o $@
mellifera-engine-probe.elf: mellifera-engine-probe.o
	$(CC) $(LDFLAGS) $< -lnx -o $@
mellifera-engine-probe.nro: mellifera-engine-probe.elf
	elf2nro $< $@
clean:
	rm -f mellifera-engine-probe.o mellifera-engine-probe.elf mellifera-engine-probe.nro mellifera-engine-probe.map
