IMAGE := orchestrator-flow:ghc-9.0.2
RUN := docker run --rm --network none --user $(shell id -u):$(shell id -g) -v "$(CURDIR):/work:ro" -v "$(CURDIR)/.build:/work/.build" $(IMAGE)
GHC := ghc -Wall -isrc

.PHONY: image build test run repl
image:
	docker build -t $(IMAGE) .
	mkdir -p .build/app .build/test

build: image
	$(RUN) $(GHC) -outputdir .build/app app/Main.hs -o .build/oflow

test: build
	$(RUN) $(GHC) -outputdir .build/test test/Main.hs -o .build/tests
	$(RUN) .build/tests
	$(RUN) .build/oflow check examples/workflow.flow
	$(RUN) .build/oflow outline examples/workflow.flow > .build/outline.txt
	diff -u test/outline.txt .build/outline.txt

run: build
	$(RUN) .build/oflow outline examples/workflow.flow

repl: image
	docker run --rm -it --network none --user $(shell id -u):$(shell id -g) -v "$(CURDIR):/work:ro" $(IMAGE) ghci -isrc src/Outline.hs
