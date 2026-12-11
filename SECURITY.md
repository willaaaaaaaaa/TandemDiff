# Security Policy

## Supported versions

Security fixes target `main` and the latest tagged release on [GitHub Releases](https://github.com/willaaaaaaaaa/TandemDiff/releases).

## Reporting a vulnerability

Use [GitHub Private Vulnerability Reporting](https://github.com/willaaaaaaaaa/TandemDiff/security/advisories/new) to report suspected security issues privately. Do not open a public issue or pull request for an undisclosed vulnerability.

Include:

- Affected version or commit SHA.
- macOS version and CPU architecture (`arm64` or `x86_64`).
- Minimal reproduction steps using disposable files.
- Expected versus observed impact.

## Scope

In-scope reports include unsafe filesystem writes or overwrites, symlink or path-traversal bypasses, unintended metadata or permission loss on replaced targets, and release-artifact integrity issues. Local and GitHub Release builds currently use ad hoc signing without Apple notarization, as documented in [compatibility and distribution](docs/design/compatibility.md#distributing-a-binary).
