#!/usr/bin/env bash
# Steam LinFix. Copyright (C) 2026 Elio. SPDX-License-Identifier: AGPL-3.0-only
# Also used by v1.0.x, whose archive reader does not preserve executable bits.
set -eu
cd "$(dirname "$0")"
if [ -f installer/Cargo.toml ]; then
    bash build.sh --core
fi
chmod +x defaults/linfix
exec ./defaults/linfix install-local "$PWD"
