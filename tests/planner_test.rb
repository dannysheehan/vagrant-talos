# frozen_string_literal: true

require "minitest/autorun"
require_relative "../lib/vagrant_talos/planner"

class PlannerTest < Minitest::Test
  Error = VagrantTalos::Driver::Error

  def setup
    @settings = { hostname: "worker-1", name: "demo", pool: "guests", mount: "/data",
                  library: "images", image: "base.img", link: "eth0", digest: "sha256:" + "a" * 64,
                  user_data: "#cloud-config\n", cpu: 1, memory_gib: 1, disk_gib: 8,
                  cpu_budget: 2, memory_budget_gib: 2, disk_budget_gib: 16 }
    @driver = VagrantTalos::Driver.new("/bin/test", "/example", "worker-1")
    @planner = VagrantTalos::Planner.new(@driver, @settings)
    @queries = {
      "hostname" => "worker-1",
      "virtualmachinestatuses" => "",
      "machineconfig" => YAML.dump("spec" => "kind: MachineConfig\n"),
      "/proc/meminfo" => "MemAvailable: 5000000 kB",
      "/sys/fs/cgroup/virtualmachines.partition/memory.max" => "max",
      "storagepoolstatuses" => "spec: {phase: ready, targetPath: /data/guests}",
      "mounts" => "node device 50 1 49 2% /data",
      "storage-pool" => "NODE NAME SIZE\n",
      "content-library" => "node #{@settings[:digest]} base.img 1"
    }
    data = @queries
    @driver.define_singleton_method(:read) { |*args| data.fetch(args[1] || args[0]) }
    @driver.define_singleton_method(:preview) { |_| raise "unexpected preview" }
  end

  def test_identical_definition_and_drift
    @queries["machineconfig"] = YAML.dump("spec" => YAML.dump(@planner.definition))
    @queries["virtualmachinestatuses"] = "metadata: {id: demo}\nspec: {powerState: stopped, stage: ready}"
    assert_equal :unchanged, @planner.plan
    @settings[:cpu] = 2
    assert_raises(Error) { @planner.plan }
  end

  def test_missing_tracked_definition_cannot_be_recreated
    assert_raises(Error) { @planner.plan(tracked: true) }
    assert_raises(Error) { @planner.plan(start: true) }
  end

  def test_pending_status
    @queries["machineconfig"] = YAML.dump("spec" => YAML.dump(@planner.definition))
    assert_raises(Error) { @planner.plan }
  end

  def test_all_configured_guests_consume_budget
    other = @planner.definition.merge("name" => "other", "powerState" => "stopped")
    @queries["machineconfig"] = YAML.dump("spec" => YAML.dump(other))
    %i[cpu_budget memory_budget_gib disk_budget_gib].each do |key|
      @settings[key] -= 1
      assert_raises(Error) { @planner.plan }
      @settings[key] += 1
    end
  end

  def test_unavailable_resources
    { "mounts" => "node device 50 49 1 98% /data",
      "storagepoolstatuses" => "spec: {phase: ready, targetPath: /data2/guests}",
      "storage-pool" => "NODE NAME SIZE\nnode demo__root.img 8",
      "content-library" => "node sha256:wrong base.img 1",
      "/proc/meminfo" => "MemAvailable: 100 kB" }.each do |key, value|
      old = @queries[key]
      @queries[key] = value
      assert_raises(Error) { @planner.plan }
      @queries[key] = old
    end
  end

  def test_cgroup_headroom
    group = "/sys/fs/cgroup/virtualmachines.partition/memory."
    @queries[group + "max"] = (2 * 1024**3).to_s
    @queries[group + "current"] = (1024**3).to_s
    assert_raises(Error) { @planner.plan }
  end

  def test_invalid_fields
    { name: "-flag", digest: "latest", disk_gib: 0, link: "bad\nlink", user_data: "" }.each do |key, value|
      invalid = VagrantTalos::Planner.new(@driver, @settings.merge(key => value))
      assert_raises(Error) { invalid.definition }
    end
  end

  def test_read_rejects_mutations
    driver = VagrantTalos::Driver.new("/bin/test", "/example", "worker-1")
    assert_raises(Error) { driver.read("hv", "stop", "demo") }
    assert_raises(Error) { driver.read("patch", "machineconfig") }
  end
end
