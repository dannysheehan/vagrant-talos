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
      "machineconfig" => active_config("kind: MachineConfig\n"),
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

  def active_config(raw, version = 1)
    YAML.dump("metadata" => { "id" => "v1alpha1", "version" => version }, "spec" => raw)
  end

  def test_state_boot_and_matching_persistent_config
    raw = "kind: MachineConfig\n"
    assert_empty @planner.guests
    saved = YAML.dump("metadata" => { "id" => "persistent" }, "spec" => raw)
    @queries["machineconfig"] = saved + active_config(raw, 2)
    assert_empty @planner.guests
    ["", saved, active_config(raw, 2), saved + saved, active_config(raw) + active_config(raw),
     saved + active_config("kind: Other\n"), "spec: unknown", active_config("", 1)].each do |bad|
      @queries["machineconfig"] = bad
      assert_raises(Error) { @planner.guests }
    end
  end

  def test_identical_definition_and_drift
    @queries["machineconfig"] = active_config(YAML.dump(@planner.definition))
    @queries["virtualmachinestatuses"] = "metadata: {id: demo}\nspec: {powerState: stopped, stage: ready}"
    assert_equal :unchanged, @planner.plan
    @settings[:cpu] = 2
    assert_raises(Error) { @planner.plan }
  end

  def test_missing_tracked_definition_cannot_be_recreated
    assert_raises(Error) { @planner.plan(tracked: true) }
    assert_raises(Error) { @planner.plan(start: true) }
    assert_raises(Error) { @planner.plan(reload: true) }
  end

  def test_reload_checks_fixed_limits_before_shutdown_and_headroom_on_start
    @queries["machineconfig"] = active_config(YAML.dump(@planner.definition))
    @queries["virtualmachinestatuses"] = "metadata: {id: demo}\nspec: {powerState: running, stage: ready}"
    @queries["/proc/meminfo"] = "MemAvailable: 400000 kB"
    assert_match(/Root disk missing/, assert_raises(Error) { @planner.plan(reload: true) }.message)
    @queries["storage-pool"] += "node demo__root.img 8\n"
    assert_equal :unchanged, @planner.plan(reload: true)
    @queries["/sys/fs/cgroup/virtualmachines.partition/memory.max"] = (1024**3).to_s
    assert_match(/cgroup limit/, assert_raises(Error) { @planner.plan(reload: true) }.message)
    @queries["/sys/fs/cgroup/virtualmachines.partition/memory.max"] = "max"
    @queries["virtualmachinestatuses"] = "metadata: {id: demo}\nspec: {powerState: stopped, stage: ready}"
    assert_match(/Insufficient host RAM/, assert_raises(Error) { @planner.plan(start: true) }.message)
  end

  def test_identity_uses_the_selected_node_and_preserves_existing_ids
    owner = "1" * 32
    original = ["worker-1", "worker-1", "demo", owner].join("\0")
    plan = VagrantTalos::Planner.new(@driver, @settings, owner)
    assert_equal "vagrant-#{Digest::SHA256.hexdigest(original)}", plan.instance_id
    other = VagrantTalos::Driver.new("/bin/test", "/example", "192.0.2.11")
    refute_equal plan.instance_id, VagrantTalos::Planner.new(other, @settings, owner).instance_id
  end

  def test_pending_status
    @queries["machineconfig"] = active_config(YAML.dump(@planner.definition))
    assert_raises(Error) { @planner.plan }
  end

  def test_all_configured_guests_consume_budget
    other = @planner.definition.merge("name" => "other", "powerState" => "stopped")
    @queries["machineconfig"] = active_config(YAML.dump(other))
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

  def test_mib_guest_and_mixed_budget
    @settings[:memory_mib] = 768
    assert_raises(Error) { @planner.definition }
    @settings.delete(:memory_gib)
    assert_equal "768MiB", @planner.definition.dig("memory", "size")
    other = @planner.definition.merge("name" => "other")
    @queries["machineconfig"] = active_config(YAML.dump(other))
    @settings[:memory_mib] = 1024
    assert_equal "1GiB", @planner.memory_size
    @settings[:memory_budget_gib] = 1
    assert_raises(Error) { @planner.plan }
    @settings[:memory_mib] = 0
    assert_raises(Error) { @planner.definition }
  end

  def test_cgroup_headroom
    group = "/sys/fs/cgroup/virtualmachines.partition/memory."
    @queries[group + "max"] = (2 * 1024**3).to_s
    @queries[group + "current"] = (1024**3).to_s
    assert_raises(Error) { @planner.plan }
  end

  def test_cache_excludes_dirty_mapped_shared_and_unevictable_pages
    group = "/sys/fs/cgroup/virtualmachines.partition/memory."
    mib = 1024**2
    @queries[group + "max"] = (4096 * mib).to_s
    @queries[group + "current"] = (2816 * mib).to_s
    stats = { "file" => 1024, "inactive_file" => 512, "file_dirty" => 0,
              "file_writeback" => 0, "file_mapped" => 0, "shmem" => 0, "unevictable" => 0 }
    render = -> { stats.map { |k, v| "#{k} #{v * mib}" }.join("\n") }
    @driver.singleton_class.remove_method(:preview)
    @driver.define_singleton_method(:preview) { |_| nil }
    @queries[group + "stat"] = render.call
    assert_equal :create, @planner.plan
    %w[file_dirty file_writeback file_mapped shmem unevictable].each do |key|
      stats[key] = 1
      @queries[group + "stat"] = render.call
      assert_raises(Error) { @planner.plan }
      stats[key] = 0
    end
    @queries[group + "stat"] = "file 0"
    assert_raises(Error) { @planner.plan }
    stats["inactive_file"] = 1024
    @queries[group + "stat"] = render.call
    @queries[group + "current"] = (3072 * mib).to_s
    assert_equal :create, @planner.plan
    @queries[group + "current"] = (3072 * mib + 1).to_s
    assert_raises(Error) { @planner.plan }
  end

  def test_cache_credit_cannot_exceed_one_gib
    group = "/sys/fs/cgroup/virtualmachines.partition/memory."
    mib = 1024**2
    @queries[group + "max"] = (4096 * mib).to_s
    @queries[group + "current"] = (3584 * mib + 1).to_s
    @queries[group + "stat"] = "file 3221225472\ninactive_file 3221225472\nfile_mapped 0\n" \
                               "file_dirty 0\nfile_writeback 0\nshmem 0\nunevictable 0"
    error = assert_raises(Error) { @planner.plan }
    assert_includes error.message, "cache credit 1024 MiB"
    @queries[group + "current"] = "-1"
    assert_raises(Error) { @planner.plan }
  end

  def test_cached_restart_respects_limit_and_free_reserve
    group = "/sys/fs/cgroup/virtualmachines.partition/memory."
    mib = 1024**2
    @settings.delete(:memory_gib)
    @settings.merge!(memory_mib: 768, memory_budget_gib: 4, cpu_budget: 4, disk_budget_gib: 32)
    other = @planner.definition.merge("name" => "other", "memory" => { "size" => "3GiB" })
    @queries["machineconfig"] = active_config(YAML.dump_stream(other, @planner.definition))
    @queries["virtualmachinestatuses"] = "metadata: {id: demo}\nspec: {powerState: stopped, stage: ready}"
    @queries[group + "max"] = (5120 * mib).to_s
    @queries[group + "current"] = (4375 * mib).to_s
    @queries[group + "stat"] = "file 1955581952\ninactive_file 1953136640\nfile_mapped 27082752\n" \
                               "file_dirty 0\nfile_writeback 0\nshmem 90112\nunevictable 0"
    @queries["storage-pool"] += "node demo__root.img 8\n"
    2.times { assert_equal :unchanged, @planner.plan(start: true) }
    @queries[group + "current"] = (4864 * mib + 1).to_s
    error = assert_raises(Error) { @planner.plan(start: true) }
    assert_includes error.message, "Free 255 MiB"
    @queries[group + "current"] = "0"
    @queries[group + "max"] = (4352 * mib - 1).to_s
    assert_raises(Error) { @planner.plan(start: true) }
  end

  def quiet_group
    @settings.delete(:memory_gib)
    @settings.merge!(memory_mib: 704, cpu_budget: 4, memory_budget_gib: 4, allow_extended_cache_credit: true)
    other = @planner.definition.merge("name" => "other", "memory" => { "size" => "3GiB" })
    @queries["machineconfig"] = active_config(YAML.dump(other))
    @driver.singleton_class.remove_method(:preview)
    @driver.define_singleton_method(:preview) { |_| nil }
    @planner.define_singleton_method(:sleep) { |_| nil }
    group = "/sys/fs/cgroup/virtualmachines.partition/memory."
    @queries[group + "max"] = "5368709120"
    @queries[group + "current"] = "5366804480"
    @queries[group + "high"] = "max"
    @queries[group + "stat"] = "file 2462117888\ninactive_file 2460487680\nfile_mapped 26906624\n" \
                               "file_dirty 0\nfile_writeback 0\nshmem 90112\nunevictable 0"
    @queries[group + "events"] = "high 0\nmax 275\noom 0\noom_kill 0"
    @queries[group + "pressure"] = %w[some full].map { |k| "#{k} avg10=0.00 avg60=0.00 avg300=0.00 total=4558" }.join("\n")
    group
  end

  def test_cache_extension_requires_explicit_boolean_and_fixed_budget
    quiet_group
    [nil, false, "true"].each do |flag|
      @settings[:allow_extended_cache_credit] = flag
      assert_raises(Error) { @planner.plan }
    end
    @settings[:allow_extended_cache_credit] = true
    assert_equal :create, @planner.plan
    @settings[:memory_budget_gib] = 3
    assert_raises(Error) { @planner.plan }
  end

  def test_extended_credit_bounds_and_exclusions
    group = quiet_group
    @queries[group + "current"] = @queries[group + "max"]
    @settings[:memory_mib] = 768
    assert_equal :create, @planner.plan
    @settings[:memory_mib] = 769
    assert_raises(Error) { @planner.plan }
    @settings[:memory_mib] = 704
    @queries[group + "stat"] = @queries[group + "stat"].sub("file_dirty 0", "file_dirty 200000000")
    assert_raises(Error) { @planner.plan }
  end

  def test_extended_credit_rejects_pressure_oom_and_incomplete_data
    group = quiet_group
    { "pressure" => ["", "full avg10=0.00 avg60=0.00 avg300=0.00 total=42",
                     @queries[group + "pressure"].sub("avg60=0.00", "avg60=0.01")],
      "high" => ["4000000000"], "events" => ["high 0", "high 0\nmax 1\noom 1\noom_kill 0"],
      "stat" => ["file 123", "file 0\nfile 1"] }.each do |key, values|
      original = @queries[group + key]
      values.each do |value|
        @queries[group + key] = value
        assert_raises(Error) { @planner.plan }
      end
      @queries[group + key] = original
    end
  end

  def test_extended_credit_checks_both_samples
    group = quiet_group
    { "pressure" => ["total=4558", "total=4559"], "events" => ["max 275", "max 276"],
      "stat" => ["file_dirty 0", "file_dirty 200000000"], "current" => ["5366804480", "5368709121"],
      "max" => ["5368709120", "5368709119"] }.each do |key, (from, to)|
      value = @queries[group + key] = @queries[group + key].dup
      @planner.singleton_class.remove_method(:sleep)
      @planner.define_singleton_method(:sleep) { |_| value.sub!(from, to) }
      assert_raises(Error) { @planner.plan }
      value.sub!(to, from)
    end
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
