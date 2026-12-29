#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export VAGRANT_HOME="$work/home" VAGRANT_DEFAULT_PROVIDER=talos CHECKPOINT_DISABLE=1
export TALOSCONFIG="$work/config" TALOS_NODE=192.0.2.10 TALOSCTL="$work/client"
export IMAGE_DIGEST="sha256:$(printf '%064d' 0 | tr 0 a)"
cp tests/fake_talosctl.rb "$TALOSCTL"
chmod 700 "$TALOSCTL"
cp examples/Vagrantfile "$work/"
gem build vagrant-talos.gemspec --output "$work/plugin.gem"
cd "$work"
vagrant plugin install "$work/plugin.gem" --plugin-clean-sources
vagrant talos-plan >out
grep -F 'create: demo' out
TEST_MODE=running vagrant status >out
grep -F 'running (ready)' out
TEST_MODE=running vagrant talos-list >out
grep -F 'demo  running  ready' out
for mode in wrong_host failure unexpected retained running; do
  if TEST_MODE="$mode" vagrant talos-plan >out 2>&1; then exit 1; fi
  if grep -Eq 'private|hidden' out; then exit 1; fi
done
if TEST_MODE=failure vagrant status >out 2>&1; then exit 1; fi
grep -F 'Talos query failed' out
echo "Vagrant smoke checks passed."
