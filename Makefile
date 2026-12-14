.PHONY: all generate artifacts check push-hex push-hex-docs

all: generate

generate:
	elixir generate_toolchains.exs

artifacts:
	bash download_artifacts.sh

check: generate
	mix format --check-formatted
	@set -e; for tc in nerves_toolchain_*/; do \
		echo "Checking $$tc..."; \
		(cd "$$tc" && mix deps.get && mix compile && mix docs && mix hex.build); \
	done

push-hex: check
	@set -e; for tc in nerves_toolchain_*/; do \
		(cd "$$tc" && mix hex.publish --yes); \
	done

push-hex-docs: generate
	@set -e; for tc in nerves_toolchain_*/; do \
		(cd "$$tc" && mix deps.get && mix hex.publish docs --yes); \
	done
