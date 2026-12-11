SHELL := /bin/bash

.PHONY: all check lint test format install

all: check

check: lint test

lint:
	bash -n fast_ventoy.sh install.sh
	shellcheck -x -S warning fast_ventoy.sh install.sh tests/helpers/setup.bash completions/fast-ventoy.bash
	shfmt -d -i 4 -ci fast_ventoy.sh install.sh completions/fast-ventoy.bash

test:
	bats tests/

format:
	shfmt -w -i 4 -ci fast_ventoy.sh install.sh completions/fast-ventoy.bash

install:
	./install.sh
