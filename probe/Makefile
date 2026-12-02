ifndef DEVKITPRO
$(error DEVKITPRO must be set)
endif
include $(DEVKITPRO)/libnx/switch_rules
REVISION ?= unknown
ARCH := -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE
CFLAGS := -O2 -g -Wall -Wextra -ffunction-sections -fdata-sections $(ARCH) -D__SWITCH__ -I$(DEVKITPRO)/libnx/include -DXOF_REVISION=\"$(REVISION)\"
LDFLAGS := $(ARCH) -specs=$(DEVKITPRO)/libnx/switch.specs -Wl,-Map,xof-probe.map -L$(DEVKITPRO)/libnx/lib
.PHONY: all clean
all: xof-probe.nro
xof-probe.o: main.c
	$(CC) $(CFLAGS) -c $< -o $@
xof-probe.elf: xof-probe.o
	$(CC) $(LDFLAGS) $< -lnx -o $@
xof-probe.nro: xof-probe.elf
	elf2nro $< $@
clean:
	rm -f xof-probe.o xof-probe.elf xof-probe.nro xof-probe.map
