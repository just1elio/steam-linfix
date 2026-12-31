#!/usr/bin/env bash
# Steam LinFix. Copyright (C) 2026 Elio. SPDX-License-Identifier: AGPL-3.0-only
set -eu
cd "$(dirname "$0")"
exec ./defaults/linfix gui "$PWD"
