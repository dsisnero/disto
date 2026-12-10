.PHONY: install update format lint test build clean allblue build-allblue test-allblue clean-allblue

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

allblue:
	./scripts/fetch-allblue.sh

build-allblue: allblue
	crystal build src/cli.cr -Dallblue -o bin/disto-allblue \
		--link-flags "-L$(CURDIR)/vendor/allblue/lib -lallblue_shim -lallblue -Wl,-rpath,$(CURDIR)/vendor/allblue/lib"

test-allblue: allblue
	crystal spec -Dallblue \
		--link-flags "-L$(CURDIR)/vendor/allblue/lib -lallblue_shim -lallblue -Wl,-rpath,$(CURDIR)/vendor/allblue/lib"

clean-allblue:
	rm -rf vendor/allblue
