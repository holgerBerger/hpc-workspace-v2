# AGENTS.md — hpc-workspace-v2

> HPC workspace management tool suite v2. Manages temporary scratch directories on HPC clusters with expiration, extensions, and admin controls.

## Essential Commands

| Action | Command |
|--------|---------|
| Configure (debug+tests) | `cmake --preset debug` |
| Build (debug) | `cmake --build --preset debug -j` |
| Build (release) | `cmake --build --preset release -j` |
| Unit tests | `ctest --preset debug` |
| Bats CLI tests (non-root) | `bats bats/test --filter-tags '!sudo'` |
| Bats CLI tests (root) | `sudo bats bats/test --filter-tags sudo` |
| Format | `cmake --build --preset format` |

All commands use CMake presets (`--preset`). The `debug` preset also enables ASAN/UBSAN/leak sanitizers.

## Layout

- `src/`: one `ws_*.cpp` per CLI tool; shared code (`config`, `dbv1`, `caps`, `user`, `utils`) is in the `ws_common` library, `mail` is separate
- `bin/`: shell tools `ws_share` and `ws_extend`
- `tests/`: Catch2 unit tests, one `X_test.cpp` per module
- `bats/test/`: CLI tests, one file per tool; configs in `bats/ws.conf` and `bats/ws.d/`

## Privilege Model (Critical Gotcha)

The privilege system has **three modes**, selected at compile-time (can exclude capability mode if not available) and runtime:

1. **Capabilities mode** (`WS_CAPA` defined, `libcap` found): Tools use Linux capabilities instead of SUID. Checked via `Cap::hasCaps()`.
2. **SUID mode** (no libcap): Binaries are setuid root. Checked via `Cap::isSetuid()`.
3. **User mode** (running as regular user, no elevation): For testing. Checked via `Cap::isUserMode()`.

The `Cap` class wraps all privilege operations. Tools call `raise_cap()` before privileged ops and `drop_caps()` after. Tests use user mode (no SUID needed) — bats tests in `bats/test/` run without root unless tagged `@sudo`.

**Gotcha**: `ws_restore` asks an interactive human check (`utils::new_ruh()`) before restoring. A post-build step copies it to `ws_restore_notest`, which skips that check (the binary name is read from `/proc/self/exe`) but really restores or deletes data; bats tests call `ws_restore_notest`. The copy must never be installed.

## Testing

### Unit Tests (Catch2)

- Tests define global `debugflag`, `traceflag`, `debuglevel` to satisfy `ws_common` links without providing real implementations

### Bats Integration Tests

- Tests set `PRESET` env var to find binaries under `build/{preset}/bin/`
- Bats tests in `bats/test_cap/` and `bats/test_setuid/` test capability and SUID modes respectively

## Configuration Format

Config and database entries are YAML, parsed by two libraries: the config code uses yaml-cpp, the database code (`dbv1.cpp`) uses rapidyaml. The `WS_RAPIDYAML_CONFIG` branches are never compiled. A migration of all YAML parsing to glaze is planned.

## Dependencies

**Gotcha** with vcpkg: `rapidyaml` header path differs — the first `if(BUILD_WITH_VCPKG)` block after the `ws_common` target in `src/CMakeLists.txt` adds vcpkg's `ryml/` subdirectory to the include path. Also, `ms-gsl` is header-only with no CMake config under vcpkg, so CMake `find_path` is used instead of `find_package`.

## Naming Conventions

- Source files: `ws_*.cpp` for tools, lowercase modules otherwise
- Variables: camelCase in classes, snake_case for CLI option variables
- Classes: PascalCase with descriptive names (`Filesystem_config`, `DBEntry`)
- Headers shall use `#ifndef FOO_H` include guards (not `#pragma once`)
- Namespaces: new code shall write `std::` explicitly; never put `using namespace` in a header. Existing `.cpp` files with `using namespace std;` can stay as they are; don't convert them in unrelated changes
- Shared helpers go into their module's namespace (`utils::`, `user::`, `mail::`); short aliases such as `namespace po = boost::program_options;` are fine in `.cpp` files
