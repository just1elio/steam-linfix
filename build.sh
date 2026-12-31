#!/usr/bin/env bash
# Steam LinFix. Copyright (C) 2026 Elio. SPDX-License-Identifier: AGPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")"
cargo build --target-dir installer/target --release --locked --manifest-path installer/Cargo.toml
exec installer/target/release/package "$@"
