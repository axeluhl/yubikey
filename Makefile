.PHONY: test check

check:
	bash -n bin/yubi-key bin/yubi-check completions/yubi-key.bash tests/run.sh tests/fake-tool

test: check
	@script -qefc 'bash tests/run.sh' /dev/null
