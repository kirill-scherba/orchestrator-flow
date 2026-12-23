#!/bin/sh
set -eu
umask 077
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
archive=oflow-linux-amd64
test "$(uname -sm)" = "Linux x86_64"
root="$work/$archive"
mkdir -p "$root/skills/orchestrator-flow" "$root/examples" "$root/docs"
cp .build/oflow README.md "$root/"
cp docs/*.md "$root/docs/"
cp examples/workflow.flow "$root/examples/"
cp skills/orchestrator-flow/SKILL.md docs/LANGUAGE.md "$root/skills/orchestrator-flow/"
tar -C "$work" -czf ".build/$archive.tar.gz" "$archive"
(cd .build && sha256sum "$archive.tar.gz" > "$archive.tar.gz.sha256" && sha256sum -c "$archive.tar.gz.sha256")
mkdir "$work/check"
tar -C "$work/check" -xzf ".build/$archive.tar.gz"
cd "$work/check/$archive"
./oflow check examples/workflow.flow
# Execute the example exactly as distributed to agents.
awk '/^```text$/ {printBlock=1; next} /^```$/ {printBlock=0} printBlock' skills/orchestrator-flow/SKILL.md > "$work/rule"
sed "/^Backlog:$/r $work/rule" examples/workflow.flow > "$work/candidate.flow"
./oflow check "$work/candidate.flow"
./oflow fmt "$work/candidate.flow" > "$work/formatted.flow"
./oflow check "$work/formatted.flow"
./oflow graph "$work/formatted.flow" --scenario docs_to_ready --agents --labels > "$work/graph"
grep -q '^flowchart TD' "$work/graph"
grep -q 'docs_to_ready' "$work/graph"
