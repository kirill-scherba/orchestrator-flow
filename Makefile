# Bookworm arm64 libc.a uses small-GOT relocations that overflow in static links.
ARCH := $(shell uname -m)
SUITE ?= $(if $(filter aarch64 arm64,$(ARCH)),trixie,bookworm)
IMAGE := orchestrator-flow:$(SUITE)-$(ARCH)
RUN := docker run --rm --network none --user $(shell id -u):$(shell id -g) -v "$(CURDIR):/work:ro" -v "$(CURDIR)/.build:/work/.build" $(IMAGE)
GHC := ghc -Wall -isrc

.PHONY: image build test run repl
image:
	docker build --build-arg SUITE=$(SUITE) -t $(IMAGE) .
	mkdir -p .build/app .build/test

build: image
	$(RUN) $(GHC) -outputdir .build/app app/Main.hs -optl-static -o .build/oflow
	$(RUN) sh -ec 'readelf -l .build/oflow > .build/elf.txt && ! grep -q INTERP .build/elf.txt'

test: build
	$(RUN) $(GHC) -outputdir .build/test test/Main.hs -o .build/tests
	$(RUN) .build/tests
	$(RUN) .build/oflow check examples/workflow.flow
	$(RUN) .build/oflow graph examples/workflow.flow --format svg --show-disabled > .build/test.svg
	grep -q "<svg" .build/test.svg
	$(RUN) .build/oflow outline examples/workflow.flow > .build/outline.txt
	diff -u test/outline.txt .build/outline.txt

run: build
	$(RUN) .build/oflow outline examples/workflow.flow

repl: image
	docker run --rm -it --network none --user $(shell id -u):$(shell id -g) -v "$(CURDIR):/work:ro" $(IMAGE) ghci -isrc src/Outline.hs

.PHONY: example
example: build
	$(RUN) env -i OPENCODE_URL=fixture GITHUB_TOKEN=fixture GITHUB_MCP_URL=fixture \
	    GITLAB_MCP_URL=fixture MEMORY_MCP_URL=fixture DISCORD_MCP_URL=fixture \
	    PROLOG_MCP_URL=fixture DISCORD_WEBHOOK_URL=fixture \
	    .build/oflow encode examples/workflow.flow > .build/example.json.tmp
	mv .build/example.json.tmp .build/example.json

.PHONY: graph
graph: build
	$(RUN) .build/oflow graph examples/workflow.flow --agents --show-disabled --format svg > .build/workflow.svg.tmp
	mv .build/workflow.svg.tmp .build/workflow.svg

.PHONY: package
package: build
	sh test/package.sh
