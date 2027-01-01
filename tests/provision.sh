#!/bin/sh
# Run inside smoke.sh's isolated Vagrant home with a running, owned VM.
set -eu
export PATH="$PWD:$PATH"
cat >ssh <<'FAKE'
#!/bin/sh
set -eu
case "$*" in
  *BatchMode=yes*StrictHostKeyChecking=yes*talos_known_hosts*ubuntu@192.0.2.20*) ;;
  *) exit 3 ;;
esac
cmd=$(cat)
case "$cmd" in
  true) ;;
  'timeout 180 cloud-init status --wait') exit "${CLOUD_EXIT:-0}" ;;
  'mkdir -m 700 /tmp/vagrant-talos-'*) echo mkdir >>calls ;;
  'rm -f /tmp/vagrant-talos-'*) echo cleanup >>calls ;;
  'chmod +x '*)
    case "$*" in
      *'sudo -n -- /bin/sh -s') echo privileged >>calls ;;
      *) echo unprivileged >>calls ;;
    esac
    echo guest-output
    echo guest-error >&2
    exit "${SCRIPT_EXIT:-0}" ;;
  *) exit 4 ;;
esac
FAKE
cat >scp <<'FAKE'
#!/bin/sh
set -eu
case "$*" in
  *-B*StrictHostKeyChecking=yes*talos_known_hosts*ubuntu@192.0.2.20:/tmp/config.txt) echo file >>calls; exit 0 ;;
  *-B*StrictHostKeyChecking=yes*talos_known_hosts*ubuntu@192.0.2.20:/tmp/vagrant-talos-*/script) echo upload >>calls; exit "${UPLOAD_EXIT:-0}" ;;
  *) exit 5 ;;
esac
FAKE
chmod 700 ssh scp
echo 'echo path-test' >setup.sh
cat >>Vagrantfile <<'RUBY'

Vagrant.configure("2") do |config|
  if ENV["BAD_PATH"]
    config.vm.provision "shell", inline: "true", upload_path: "/tmp/shared-script"
  end
  config.vm.provision "setup", type: "shell", inline: "echo inline-test", privileged: false
  config.vm.provision "install", type: "shell", path: "setup.sh"
end
RUBY
: >calls
vagrant up --no-provision
test ! -s calls
vagrant up >out
grep -F guest-output out
grep -F guest-error out
printf '%s\n' mkdir upload unprivileged cleanup mkdir upload privileged cleanup >expected
cmp expected calls
: >calls
vagrant up
test ! -s calls
vagrant provision --provision-with setup
printf '%s\n' mkdir upload unprivileged cleanup >expected
cmp expected calls
: >calls
if SCRIPT_EXIT=17 vagrant provision --provision-with install >out 2>&1; then exit 1; fi
grep -F 'exit 17' out
printf '%s\n' mkdir upload privileged cleanup >expected
cmp expected calls
: >calls
if CLOUD_EXIT=1 vagrant provision >out 2>&1; then exit 1; fi
grep -F 'Cloud-init did not finish' out
test ! -s calls
vagrant reload --provision-with install
cmp expected calls
: >calls
if UPLOAD_EXIT=1 vagrant provision --provision-with setup >out 2>&1; then exit 1; fi
grep -F 'SFTP upload failed' out
printf '%s\n' mkdir upload cleanup >expected
cmp expected calls
: >calls
if BAD_PATH=yes vagrant reload --provision >out 2>&1; then exit 1; fi
grep -F 'without upload_path' out
test ! -s calls
test "$(cat power)" = running
cp Vagrantfile before-transfers
mkdir files
echo example >files/config.txt
cat >rsync <<'FAKE'
#!/bin/sh
set -eu
case "$*" in
  *--delete*) exit 9 ;;
  *--exclude=.git*--exclude=.vagrant*--exclude=private*BatchMode=yes*StrictHostKeyChecking=yes*talos_known_hosts*ubuntu@192.0.2.20:/tmp/share/) echo sync >>calls ;;
  *BatchMode=yes*StrictHostKeyChecking=yes*talos_known_hosts*ubuntu@192.0.2.20:/tmp/config/) echo directory >>calls ;;
  *) exit 6 ;;
esac
exit "$RSYNC_EXIT_STATUS"
FAKE
chmod 700 rsync
export RSYNC_EXIT_STATUS=0
cat >>Vagrantfile <<'RUBY'

Vagrant.configure("2") do |config|
  config.vm.synced_folder "files", "/tmp/share", type: "rsync", rsync__exclude: ["private"]
  config.vm.provision "single", type: "file", source: "files/config.txt", destination: "/tmp/config.txt"
  config.vm.provision "tree", type: "file", source: "files", destination: "/tmp/config"
end
RUBY
vagrant up --no-provision
vagrant talos-rsync
vagrant provision --provision-with single
vagrant provision --provision-with tree
printf '%s\n' sync sync file directory >expected
cmp expected calls
if RSYNC_EXIT_STATUS=23 vagrant talos-rsync >out 2>&1; then exit 1; fi
grep -F 'Rsync failed' out
mv before-transfers Vagrantfile
: >calls
