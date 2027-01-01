#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export VAGRANT_HOME="$work/home" VAGRANT_DEFAULT_PROVIDER=talos CHECKPOINT_DISABLE=1
export TALOSCONFIG="$work/config" TALOS_NODE=192.0.2.10 TALOSCTL="$work/client"
export IMAGE_DIGEST
IMAGE_DIGEST="sha256:$(printf '%064d' 0 | tr 0 a)"
export GUEST_KEY="$work/test_key"
ssh-keygen -q -t ed25519 -N '' -C test -f "$GUEST_KEY"
cp tests/fake_talosctl.rb "$TALOSCTL"
chmod 700 "$TALOSCTL"
cp tests/multi_host.sh "$work/"
cp examples/Vagrantfile "$work/base.rb"
cp tests/provision.sh "$work/"
cp examples/Vagrantfile "$work/"
if [ "$#" -eq 1 ]; then
  cp "$1" "$work/plugin.gem"
else
  gem build vagrant-talos.gemspec --output "$work/plugin.gem"
fi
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
# Both failures look identical to Vagrant. Keep the ID until the
# authoritative definition and runtime status can be checked.
id=.vagrant/machines/default/talos/id
failed_create() {
  if TEST_MODE="$1" vagrant up --provider=talos >out 2>&1; then exit 1; fi
  grep -F 'Talos operation failed' out
  if grep -Eq 'private|hidden' out; then exit 1; fi
  test -s "$id"
  cp "$id" original-id
  test "$(cat writes)" = patch
}
(
  mkdir rejected
  cp Vagrantfile rejected/
  cd rejected
  failed_create reject_create
  vagrant status >out
  if vagrant talos-plan >out 2>&1; then exit 1; fi
  grep -F 'Tracked VM missing' out
  if vagrant up --provider=talos >out 2>&1; then exit 1; fi
  grep -F 'Ownership or definition mismatch' out
  cmp original-id "$id"
  test ! -e vm.yaml
  test ! -e disk
  test "$(cat writes)" = patch
)
failed_create lost_response
cp vm.yaml original-vm
for mode in failure missing; do
  if TEST_MODE="$mode" vagrant up --provider=talos >out 2>&1; then exit 1; fi
  cmp original-id "$id"
done
vagrant talos-plan >out
grep -F 'unchanged: demo' out
vagrant up --provider=talos --no-provision
cmp original-id "$id"
cmp original-vm vm.yaml
test "$(cat writes)" = patch
test "$(cat power)" = running
vagrant talos-plan | grep -F 'unchanged: demo'
if vagrant destroy -f >out 2>&1; then exit 1; fi
test -f vm.yaml
TEST_MODE=missing vagrant status >out
test -s .vagrant/machines/default/talos/id
cat >ssh <<'FAKE'
#!/bin/sh
case "$*" in
  *StrictHostKeyChecking=yes*talos_known_hosts*ubuntu@192.0.2.20*hostname*) echo verified ;;
  *) exit 2 ;;
esac
FAKE
chmod 700 ssh
PATH="$work:$PATH" vagrant ssh -c hostname >out
grep -F verified out
cat >scp <<'FAKE'
#!/bin/sh
case "$*" in
  *StrictHostKeyChecking=yes*talos_known_hosts*ubuntu@192.0.2.20:/tmp/test.tar) echo uploaded ;;
  *) exit 2 ;;
esac
FAKE
chmod 700 scp
PATH="$work:$PATH" vagrant upload plugin.gem /tmp/test.tar >out
grep -F uploaded out
if PATH="$work:$PATH" vagrant upload plugin.gem /tmp/failed.tar >out 2>&1; then exit 1; fi
grep -F 'SFTP upload failed' out
if TEST_MODE=low_limit vagrant reload >out 2>&1; then exit 1; fi
grep -F 'VM cgroup limit' out
test "$(cat power)" = running
vagrant reload
test "$(cat power)" = running
export PATH="$work:$PATH"
sh provision.sh
cp .vagrant/machines/default/talos/action_provision saved_marker
cp .vagrant/machines/default/talos/id saved_id
printf '%032d' 0 >.vagrant/machines/default/talos/id
if PATH="$work:$PATH" vagrant provision >out 2>&1; then exit 1; fi
grep -F "Ownership or definition mismatch" out
cmp saved_marker .vagrant/machines/default/talos/action_provision
if PATH="$work:$PATH" vagrant upload plugin.gem /tmp/test.tar >out 2>&1; then exit 1; fi
grep -F 'Ownership or definition mismatch' out
if vagrant halt >out 2>&1; then exit 1; fi
grep -F 'Ownership or definition mismatch' out
test "$(cat power)" = running
cp saved_id .vagrant/machines/default/talos/id
vagrant halt
if vagrant provision >out 2>&1; then exit 1; fi
grep -F "Start the VM first" out
test "$(cat power)" = stopped
vagrant up
test ! -s calls
vagrant halt
if TEST_MODE=unexpected vagrant destroy -f >out 2>&1; then exit 1; fi
test -f vm.yaml
vagrant destroy -f
test ! -e vm.yaml
test -f disk
if vagrant up >out 2>&1; then exit 1; fi
grep -F 'retained disk' out
sh multi_host.sh "$PWD/base.rb"
echo "Vagrant smoke checks passed."
