PY ?= python3
PREFIX ?= globus-wrapper

.PHONY: setup install uninstall test test-local lint

setup:
	$(PY) -m venv .venv
	.venv/bin/python -m pip install --upgrade pip
	.venv/bin/python -m pip install -r requirements.txt

install:
	./install.sh --prefix "$(PREFIX)" $(if $(BIN_DIR),--bin-dir "$(BIN_DIR)") --python "$(PY)"

uninstall:
	./install.sh --uninstall --prefix "$(PREFIX)" $(if $(BIN_DIR),--bin-dir "$(BIN_DIR)")

test: setup
	tests/smoke.sh --confirm

test-local: setup
	tests/local.sh

lint:
	shellcheck bin/*.sh lib/*.sh tests/*.sh