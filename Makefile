.PHONY: install update format lint lint-native test build build-bluez build-btleplug \
	release build-static native test-btleplug clean clean-native macos example

BTLE_DIR := native/disto_ble
BTLE_LIB := $(CURDIR)/$(BTLE_DIR)/target/release
BTLE_LDFLAGS := -L$(BTLE_LIB) -ldisto_ble -Wl,-rpath,$(BTLE_LIB)

# Directory holding only libdisto_ble.a, so `-ldisto_ble` (from the
# `@[Link("disto_ble")]` annotation) resolves to the static archive instead of
# the dylib. Selecting the .a is the only reliable way on macOS: ld has no
# -Bstatic.
BTLE_STATIC_DIR := $(CURDIR)/$(BTLE_DIR)/target/static
UNAME_S := $(shell uname -s)
ifeq ($(UNAME_S),Darwin)
# btleplug's CoreBluetooth/objc2 code needs these frameworks when static.
BTLE_STATIC_LDFLAGS := -L$(BTLE_STATIC_DIR) -framework CoreBluetooth -framework Foundation
else
# Linux: btleplug talks to BlueZ through libdbus.
BTLE_STATIC_LDFLAGS := -L$(BTLE_STATIC_DIR) -ldbus-1 -lpthread -ldl -lm
endif

install:
	shards install

update:
	shards update

format:
	crystal tool format src spec examples

lint:
	crystal tool format --check src spec examples
	ameba src spec

test:
	crystal spec

# The default binary talks BLE through the btleplug bridge, which covers Linux
# (BlueZ), macOS (CoreBluetooth) and Windows (WinRT). It therefore needs Rust
# (`make native`); use `make build-bluez` where cargo is unavailable.
build: native
	@mkdir -p bin
	crystal build src/cli.cr -Dbtleplug -o bin/disto \
		--link-flags "$(BTLE_LDFLAGS)"
	@cp bin/disto bin/disto-btleplug

# BlueZ-only binary: no Rust, no shared library, Linux only.
build-bluez:
	@mkdir -p bin
	crystal build src/cli.cr -o bin/disto-bluez

# Optimized build. Same dynamic bridge and rpath as `build`.
release: native
	@mkdir -p bin
	crystal build src/cli.cr -Dbtleplug --release -o bin/disto-release \
		--link-flags "$(BTLE_LDFLAGS)"

# Optimized build with the Rust bridge linked in statically: bin/disto-static
# has no libdisto_ble.dylib/.so dependency (it still links libc, libgc and
# OpenSSL dynamically). This is the closest to a portable binary on macOS,
# where `crystal build --static` cannot work (no static libc/crt0.o).
build-static: native
	@mkdir -p $(BTLE_STATIC_DIR) bin
	@cp $(BTLE_LIB)/libdisto_ble.a $(BTLE_STATIC_DIR)/
	crystal build src/cli.cr -Dbtleplug --release -o bin/disto-static \
		--link-flags "$(BTLE_STATIC_LDFLAGS)"

clean:
	rm -rf ./temp/*

native:
	cargo build --release --manifest-path $(BTLE_DIR)/Cargo.toml

lint-native:
	cargo fmt --check --manifest-path $(BTLE_DIR)/Cargo.toml

# Kept for older docs/scripts: `build` already includes btleplug.
build-btleplug: build

test-btleplug: native
	crystal spec -Dbtleplug --link-flags "$(BTLE_LDFLAGS)"

# macOS has no BlueZ: CoreBluetooth is reached through the btleplug bridge.
# See docs/macos.md for prerequisites and the Bluetooth permission prompt.
macos: build
	@echo "built bin/disto (CoreBluetooth via btleplug) - see docs/macos.md"

# Run the public-API example (Disto::Session) against real hardware.
example: native
	crystal run examples/measure.cr -Dbtleplug --link-flags "$(BTLE_LDFLAGS)"

clean-native:
	rm -rf $(BTLE_DIR)/target
