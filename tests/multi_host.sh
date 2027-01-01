#!/bin/sh
# Called by smoke.sh after the original project is retired.
set -eu
mkdir multi
cd multi
export MULTI_HOST="$PWD"
mkdir worker-1 worker-2
cp "$1" Vagrantfile
cat >>Vagrantfile <<'RUBY'
Vagrant.configure("2") do |config|
  config.vm.define "left" do |vm|
    vm.vm.provider :talos do |t|
      t.node = ENV["LEFT"] if ENV.key?("LEFT")
    end
  end
  config.vm.define "right" do |vm|
    vm.vm.provider :talos do |t|
      t.hostname = "worker-2"
      t.node = "192.0.2.11"
    end
  end
end
RUBY
# Both hosts deliberately use the same guest name.
vagrant talos-plan left | grep -F 'create: demo on worker-1'
vagrant talos-plan right | grep -F 'create: demo on worker-2'
vagrant up --no-parallel
test -s worker-1/vm.yaml
test -s worker-2/vm.yaml
export LEFT="$TALOS_NODE"
unset TALOS_NODE
vagrant status >out
grep -E '^left +running' out
grep -E '^right +running' out
vagrant talos-plan left | grep -F 'unchanged: demo on worker-1'
vagrant talos-plan right | grep -F 'unchanged: demo on worker-2'
if LEFT=192.0.2.11 vagrant halt left >out 2>&1; then exit 1; fi
grep -F 'Target hostname mismatch' out
if LEFT='' TALOS_NODE=192.0.2.10 vagrant halt left >out 2>&1; then exit 1; fi
grep -F 'node or TALOS_NODE' out
test "$(cat worker-1/power)" = running
test "$(cat worker-2/power)" = running
vagrant halt right
test "$(cat worker-1/power)" = running
test "$(cat worker-2/power)" = stopped
vagrant destroy -f right
test -s worker-1/vm.yaml
test ! -e worker-2/vm.yaml
vagrant halt left
vagrant destroy -f left
test ! -e worker-1/vm.yaml
