#!/usr/bin/env ruby
# frozen_string_literal: true

require "yaml"

abort unless ARGV.shift(3) == ["--talosconfig", ENV.fetch("TALOSCONFIG"), "--nodes"]
node = ARGV.shift
hostname = { "192.0.2.10" => "worker-1", "192.0.2.11" => "worker-2" }.fetch(node)
if ENV["MULTI_HOST"]
  Dir.chdir(File.join(ENV.fetch("MULTI_HOST"), hostname))
else
  abort unless hostname == "worker-1"
end
mode = ENV.fetch("TEST_MODE", "empty")
require "base64"
vm = File.read("vm.yaml") if File.exist?("vm.yaml")
power = File.read("power") if vm
case ARGV
when %w[hv stop demo --graceful=true]
  abort unless power == "running"
  File.open("writes", "a") { |f| f.puts "stop" }
  File.write("power", "stopped")
when %w[hv start demo]
  abort unless power == "stopped"
  File.open("writes", "a") { |f| f.puts "start" }
  File.write("power", "running")
when %w[logs --kind=vm demo]
  id = YAML.safe_load(YAML.safe_load(vm).dig("guest", "cloudInit", "metaData"))["instance-id"]
  host = Base64.strict_encode64([11].pack("N") + "ssh-ed25519" + [32].pack("N") + ("x" * 32))
  puts "VT-SSH #{id} 192.0.2.20 #{host}\\x0d"
when %w[get hostname -o jsonpath={.spec.hostname}]
  puts mode == "wrong_host" ? "worker-2" : hostname
when %w[get virtualmachinestatuses -o yaml]
  puts "metadata: {id: demo}\nspec: {powerState: #{power}, stage: ready}" if vm && mode != "missing"
  abort "private diagnostic" if mode == "failure"
  puts "metadata: {id: demo}\nspec: {powerState: running, stage: ready}" if mode == "running"
when %w[get machineconfig -o yaml]
  raw = "kind: MachineConfig\nprivate: hidden\n" + vm.to_s
  puts YAML.dump("metadata" => { "id" => "v1alpha1", "version" => vm ? 2 : 1 }, "spec" => raw)
  puts YAML.dump("metadata" => { "id" => "persistent" }, "spec" => raw) if vm
when %w[read /proc/meminfo]
  puts "MemAvailable: 8000000 kB"
when %w[read /sys/fs/cgroup/virtualmachines.partition/memory.max]
  puts (mode == "low_limit" ? 1 : 8) * 1024**3
when %w[read /sys/fs/cgroup/virtualmachines.partition/memory.current]
  puts 1024**3
when %w[get storagepoolstatuses guests -o yaml]
  puts "spec: {phase: ready, targetPath: /var/mnt/guests/guests}"
when %w[mounts]
  puts "worker-1 /dev/example 50 5 45 10% /var/mnt/guests"
when %w[hv storage-pool list guests]
  puts "NODE NAME SIZE"
  puts "worker-1 demo__root.img 8" if mode == "retained" || File.exist?("disk")
when %w[hv content-library list images]
  puts "worker-1 sha256:#{'a' * 64} ubuntu.img 1"
else
  dry = ARGV.delete("--dry-run")
  abort unless ARGV.size == 5 && ARGV.take(4) == %w[patch machineconfig --mode=no-reboot --patch]
  file = ARGV.last.delete_prefix("@")
  abort unless (File.stat(file).mode & 0o077).zero?

  data = File.read(file)
  patch = YAML.safe_load(data)
  abort unless patch["kind"] == "VirtualMachineConfig" && patch["name"] == "demo"
  remove = patch["$patch"] == "delete"
  abort unless remove == !vm.nil?
  File.open("writes", "a") { |f| f.puts "patch" } unless dry
  if dry
    puts "--- a", "+++ b"
    warn(remove ? "+private: hidden" : "-private: hidden") if mode == "unexpected"
    (remove ? vm : data).each_line { |line| print (remove ? "-" : "+") + line }
  elsif remove
    abort unless power == "stopped"
    File.unlink("vm.yaml")
  else
    abort "private diagnostic" if mode == "reject_create"
    abort if File.exist?("disk")
    File.write("vm.yaml", data)
    File.write("disk", "retained")
    File.write("power", "running")
    abort "private diagnostic" if mode == "lost_response"
  end
end
