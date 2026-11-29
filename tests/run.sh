#!/usr/bin/env bash
# Runs the test suites, each in its own process. Uses luajit, or Neovim's built-in LuaJIT (nvim -l).
set -u
cd "$(dirname "$0")/.."
if command -v luajit >/dev/null 2>&1; then lua=(luajit)
elif command -v nvim >/dev/null 2>&1; then lua=(nvim -l)
else echo "needs luajit or nvim on PATH" >&2; exit 2; fi
failed=0
for f in tests/*_test.lua; do
	out=$("${lua[@]}" "$f" 2>&1); code=$?
	printf '%-32s %s\n' "$f" "$(printf '%s\n' "$out" | tail -n 1)"
	if [ $code -ne 0 ]; then printf '%s\n' "$out" | grep -v '^PASS ' | sed 's/^/    /'; failed=1; fi
done
exit $failed
