# Mellifera Engine

Native Horizon OS / AArch64 porting project for Nintendo Switch, targeting nillerusr's Source Engine implementation as the technical upstream: https://github.com/nillerusr/source-engine.

First game target: [Hidden-NX](https://github.com/DaemonArchangel/hidden-nx), based on Hidden: Rebuild. The goal is to adapt the existing engine and retain its Waf build system, not rewrite Source. Stock-clock performance, diagnostics and reproducible builds are core requirements.

Status: native platform and filesystem bring-up validated on Switch; MathLib compilation and exported-symbol linkage passed. See DEVELOPMENT.md for engineering gates.

The repository is public as of 2026-12-03. The owner elected to use standard public GitHub Actions runners to reduce CI costs and make development accessible. Upstream source is fetched temporarily at a pinned revision, not vendored into the repository; upstream provenance and redistribution permissions remain unresolved. Public CI retains diagnostic logs and downloadable, unencrypted runtime test NRO artifacts after successful builds. These are development tests, not a complete engine release. The owner has deferred resolution of upstream redistribution permissions.
