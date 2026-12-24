#!/bin/sh
set -eu
umask 077
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
exe=oflow
case "$(uname -sm)" in
    "Linux x86_64") platform=linux-amd64 ;;
    "Linux aarch64"|"Linux arm64") platform=linux-arm64 ;;
    "Darwin x86_64") platform=macos-amd64 ;;
    "Darwin arm64") platform=macos-arm64 ;;
    MINGW*" x86_64" | MSYS*" x86_64") platform=windows-amd64; exe=oflow.exe ;;
    *) echo "Unsupported packaging host" >&2; exit 1 ;;
esac
if [ -n "${1:-}" ] && [ "$1" != "$platform" ]; then
    echo "Expected $1, detected $platform" >&2
    exit 1
fi
archive=oflow-$platform
version=$(awk '/^version:/ {print $2}' oflow.cabal)
[ -n "$version" ]
[ "${GITHUB_REF_NAME:-v$version}" = "v$version" ] || { echo "Tag and Cabal version differ" >&2; exit 1; }
root="$work/$archive"
mkdir -p "$root/skills/orchestrator-flow" "$root/examples" "$root/docs"
cp ".build/$exe" README.md "$root/"
cp docs/*.md "$root/docs/"
cp examples/workflow.flow "$root/examples/"
cp skills/orchestrator-flow/SKILL.md docs/LANGUAGE.md "$root/skills/orchestrator-flow/"
out="$PWD/.build"
mkdir "$work/check"
if [ "$exe" = oflow.exe ]; then
    file=$archive.zip
    (cd "$work" && 7z a -tzip "$file" "$archive" && 7z x "$file" -ocheck)
    cp "$work/$file" "$out/"
else
    file=$archive.tar.gz
    tar -C "$work" -czf "$out/$file" "$archive"
    tar -C "$work/check" -xzf "$out/$file"
fi
checksum() {
    if command -v sha256sum >/dev/null; then sha256sum "$@"
    else shasum -a 256 "$@"
    fi
}
(cd "$out" && checksum "$file" > "$file.sha256" && checksum -c "$file.sha256")
cd "$work/check/$archive"
test "$("./$exe" --version | tr -d "\r")" = "oflow $version"
"./$exe" --help > "$work/help"
grep -q "oflow graph" "$work/help"
"./$exe" check examples/workflow.flow
# Execute the example exactly as distributed to agents.
awk '/^```text$/ {printBlock=1; next} /^```$/ {printBlock=0} printBlock' skills/orchestrator-flow/SKILL.md > "$work/rule"
sed "/^Backlog:$/r $work/rule" examples/workflow.flow > "$work/candidate.flow"
"./$exe" check "$work/candidate.flow"
"./$exe" fmt "$work/candidate.flow" > "$work/formatted.flow"
"./$exe" check "$work/formatted.flow"
"./$exe" graph "$work/formatted.flow" --scenario docs_to_ready --agents --labels > "$work/graph"
grep -q '^flowchart TD' "$work/graph"
grep -q 'docs_to_ready' "$work/graph"
