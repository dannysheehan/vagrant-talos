#!/usr/bin/env ruby
# frozen_string_literal: true

require "yaml"

abort unless ARGV.shift(4) == ["--talosconfig", ENV.fetch("TALOSCONFIG"), "--nodes", "192.0.2.10"]
mode = ENV.fetch("TEST_MODE", "empty")
case ARGV
when %w[get hostname -o jsonpath={.spec.hostname}]
  puts mode == "wrong_host" ? "worker-2" : "worker-1"
when %w[get virtualmachinestatuses -o yaml]
  abort "private diagnostic" if mode == "failure"
  puts "metadata: {id: demo}\nspec: {powerState: running, stage: ready}" if mode == "running"
when %w[get machineconfig persistent -o yaml]
  puts YAML.dump("spec" => "kind: MachineConfig\nprivate: hidden\n")
when %w[read /proc/meminfo]
  puts "MemAvailable: 8000000 kB"
when %w[read /sys/fs/cgroup/virtualmachines.partition/memory.max]
  puts 8 * 1024**3
when %w[read /sys/fs/cgroup/virtualmachines.partition/memory.current]
  puts 1024**3
when %w[get storagepoolstatuses guests -o yaml]
  puts "spec: {phase: ready, targetPath: /var/mnt/guests/guests}"
when %w[mounts]
  puts "worker-1 /dev/example 50 5 45 10% /var/mnt/guests"
when %w[hv storage-pool list guests]
  puts "NODE NAME SIZE"
  puts "worker-1 demo__root.img 8" if mode == "retained"
when %w[hv content-library list images]
  puts "worker-1 sha256:#{'a' * 64} ubuntu.img 1"
else
  abort unless ARGV.size == 6 && ARGV.take(5) == %w[patch machineconfig --mode=no-reboot --dry-run --patch]

  file = ARGV.last.delete_prefix("@")
  abort unless (File.stat(file).mode & 0o077).zero?

  data = File.read(file)
  vm = YAML.safe_load(data)
  abort unless vm["kind"] == "VirtualMachineConfig" && vm["name"] == "demo"
  puts "--- a", "+++ b"
  warn "-private: hidden" if mode == "unexpected"
  data.each_line { |line| print "+#{line}" }
end
