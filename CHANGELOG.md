## Unreleased

- Add a `specification` option to `PactMockService` (`PactSpecVersion.v3` by default, or `PactSpecVersion.v4`), so V4-only matchers such as `PactMatchers.ArrayContaining` are written into a V4 pact.
- Start the mock server with `pactffi_create_mock_server_for_transport`, which works with Pact FFI 0.4.x and 0.5.x. `pactffi_create_mock_server_for_pact` was removed in 0.5.
- Install Pact FFI 0.5.14 by default.
- Verify the downloaded library against the release's `.sha256` file and a pinned checksum before installing it, and skip the download when the verified library is already installed.

## 0.9.0

- feat: add support for query parameters

## 0.8.0

- Wrong naming for PactMatchers Regex by @matthewshirley
- Implement Support for ARM and Use Latest libpact_ffi Library by @matthewshirley
- Release Memory After FFI Calls by @matthewshirley


## 0.7.0

- chore: upgrade dart ffi package

## 0.6.0

- feat: improved interaction mismatch output
- chore: support pact_ffi@0.3.3 library
- chore: permit content types other than json

## 0.5.0

### Breaking Changes
- chore: remove description requirement when creating an interaction

### Other
- chore: update docs to better describe library uses and usage

## 0.4.0

- feat: support parameters and multiple provider states

## 0.3.2

- feat: add uuid and email matchers
- chore: remove bold logging library

## 0.3.1

- chore: export matchers

## 0.3.0

- chore: use install executable to obtain libpact

## 0.2.0

- feat: implement dsl for creating pact matchers

## 0.0.1

- Initial version.
