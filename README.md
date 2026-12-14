# Nerves Toolchains

This repository generates the architecture-specific Hex packages used by Nerves
projects. The compilers are built and published separately by
[nerves-project/toolchain_builder](https://github.com/nerves-project/toolchain_builder).
This repository publishes the same archive bytes under the filenames that Nerves
v1 expects. Find the renamed archives in [GitHub Releases](https://github.com/nerves-project/toolchains/releases).

## Generate and check the Hex packages

Use Elixir 1.18 or later to run `make generate`. For each package,
`toolchain_config.exs` selects an exact target tuple (architecture, C library,
and ABI), GCC version, and builder release from the full `toolchains.json`.
Generation runs offline and writes a package and `checksums.exs` for each
target. Run `make check` to check formatting, compile the packages, and build
their docs and Hex archives.

## Prepare a release

1. Copy the full `toolchains.json` from the builder and update the package
   selections in `toolchain_config.exs`. The packages currently select GCC
   15.3.0 from builder release `2026.12.0`.
2. Update the root `VERSION` and `CHANGELOG.md`. Use a new Hex package version
   whenever an archive changes. Generation embeds the version in `mix.exs`.
   The short fingerprint in the legacy filenames comes from `TOOLCHAIN_SOURCE`,
   which records the upstream archive prefix without the host suffix.
3. Run `make check` and `bash download_artifacts.sh` (or `make artifacts`).
   The download script verifies archives against each package's `checksums.exs`
   and saves them in the generated package directories. Non-release CI runs
   both checks without publishing anything.
4. Push a tag matching `VERSION` with a `v` prefix. Release CI runs the same
   download script, then `elixir publish_release.exs` to create the GitHub
   release with the matching changelog notes and attach all verified archives.
   After the GitHub release succeeds, CI runs the package checks and publishes
   the Hex packages and docs using
   [Hex Workload Identity](https://hex.pm/docs/workload-identity).

To prepare just one package, pass its target tuple to `download_artifacts.sh`.

The current package selections include Linux x86-64, Linux arm64, Apple Silicon macOS,
and MinGW x86-64 (published as `win_x86_64` for Nerves v1). It does not contain
Intel macOS or 32-bit ARM Linux archives.
