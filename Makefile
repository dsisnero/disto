.PHONY: install update format lint lint-native test build build-bluez build-btleplug \
	native test-btleplug clean clean-native macos example

BTLE_DIR := native/disto_ble
BTLE_LIB := $(CURDIR)/$(BTLE_DIR)/target/release
BTLE_LDFLAGS := -L$(BTLE_LIB) -ldisto_ble -Wl,-rpath,$(BTLE_LIB)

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
