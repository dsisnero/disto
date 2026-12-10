.PHONY: install update format lint lint-native test build clean native build-btleplug test-btleplug clean-native macos example

BTLE_DIR := native/disto_ble
BTLE_LIB := $(CURDIR)/$(BTLE_DIR)/target/release
BTLE_LDFLAGS := -L$(BTLE_LIB) -ldisto_ble -Wl,-rpath,$(BTLE_LIB)

install:
	shards install

update:
	shards update

format:
	crystal tool format src spec

lint:
	crystal tool format --check src spec
	ameba src spec

test:
	crystal spec

build:
	shards build

clean:
	rm -rf ./temp/*

native:
	cargo build --release --manifest-path $(BTLE_DIR)/Cargo.toml

lint-native:
	cargo fmt --check --manifest-path $(BTLE_DIR)/Cargo.toml

build-btleplug: native
	@mkdir -p bin
	crystal build src/cli.cr -Dbtleplug -o bin/disto-btleplug \
		--link-flags "$(BTLE_LDFLAGS)"

test-btleplug: native
	crystal spec -Dbtleplug --link-flags "$(BTLE_LDFLAGS)"

# macOS has no BlueZ: CoreBluetooth is reached through the btleplug bridge.
# See docs/macos.md for prerequisites and the Bluetooth permission prompt.
macos: build-btleplug
	@echo "built bin/disto-btleplug (CoreBluetooth) - see docs/macos.md"

# Run the public-API example (Disto::Session) against real hardware.
example: native
	crystal run examples/measure.cr -Dbtleplug --link-flags "$(BTLE_LDFLAGS)"

clean-native:
	rm -rf $(BTLE_DIR)/target
