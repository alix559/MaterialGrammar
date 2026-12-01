UNAME_S := $(shell uname -s)
TREALLA_DIR := ../vendor/trealla
BUILD_DIR := ../build

ifeq ($(UNAME_S),Darwin)
    SHARED_EXT := dylib
    SHARED_FLAGS := -dynamiclib -Wl,-force_load,$(TREALLA_DIR)/libtrealla.a
    NPROC := $(shell sysctl -n hw.ncpu 2>/dev/null || echo 4)
else
    SHARED_EXT := so
    SHARED_FLAGS := -shared -Wl,--whole-archive $(TREALLA_DIR)/libtrealla.a -Wl,--no-whole-archive
    NPROC := $(shell nproc 2>/dev/null || echo 4)
endif

TARGET := $(BUILD_DIR)/libtrealla.$(SHARED_EXT)

# Feature flags must match vendor/trealla build so struct prolog_ layout agrees.
TREALLA_MAKE_FLAGS := NOTTY=1 NOSSL=1 NOFFI=1 EMBED=1
SHIM_CFLAGS := -O3 -fPIC -Wall -Wextra -Wno-unused-parameter -I$(TREALLA_DIR)/src \
    -DEMBED=1 -DUSE_THREADS=1 -D_GNU_SOURCE -D_FILE_OFFSET_BITS=64 -pthread
SHIM_LDFLAGS := -lm -pthread

LIBATOMIC := $(shell $(CC) -print-file-name=libatomic.a 2>/dev/null)
ifneq ($(wildcard $(LIBATOMIC)),)
    SHIM_LDFLAGS += $(LIBATOMIC)
endif

.PHONY: all clean

all: $(TARGET)

$(TREALLA_DIR)/GNUmakefile:
	git clone --depth 1 https://github.com/trealla-prolog/trealla.git $(TREALLA_DIR)

$(TREALLA_DIR)/libtrealla.a: $(TREALLA_DIR)/GNUmakefile
	$(MAKE) -C $(TREALLA_DIR) -j$(NPROC) $(TREALLA_MAKE_FLAGS) libtrealla.a

$(TARGET): trealla_shim.c trealla_shim.h $(TREALLA_DIR)/libtrealla.a
	@mkdir -p $(BUILD_DIR)
	$(CC) $(SHIM_CFLAGS) trealla_shim.c $(SHARED_FLAGS) $(SHIM_LDFLAGS) -o $(TARGET)

clean:
	rm -rf $(BUILD_DIR)/libtrealla.so $(BUILD_DIR)/libtrealla.dylib
	$(MAKE) -C $(TREALLA_DIR) clean
