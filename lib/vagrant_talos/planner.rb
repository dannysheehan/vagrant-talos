# frozen_string_literal: true

require "digest"
require_relative "driver"

module VagrantTalos
  class Planner
    FIELDS = %i[node hostname name pool mount library image digest link cpu memory_gib memory_mib disk_gib
                cpu_budget memory_budget_gib disk_budget_gib allow_extended_cache_credit user_data ssh_key ssh_user ssh_cidr].freeze
    Error = Driver::Error

    def initialize(driver, settings, owner = nil)
      @driver = driver
      @p = settings
      @owner = owner
    end

    def status
      %i[hostname name].each { |k| identifier(k) }
      actual = @driver.read("get", "hostname", "-o", "jsonpath={.spec.hostname}").strip
      raise Error, "Target hostname mismatch." unless actual == @p[:hostname]

      @driver.inventory.assoc(@p[:name])
    end

    def guests
      raw = machine_configuration

      docs = Driver.documents(raw)
      raise Error, "Empty machine configuration." if docs.empty?

      docs.select { |doc| doc["kind"] == "VirtualMachineConfig" }
    end

    def plan(start: false, reload: false, tracked: false, &authorize)
      vm = definition
      current = status
      guests = self.guests
      existing = guests.select { |guest| guest.fetch("name") == @p[:name] }
      unless existing.empty?
        raise Error, "Existing definition differs. Refusing adoption or replacement." unless existing == [vm]
        raise Error, "Guest status pending." unless current

        if start || reload
          capacity(guests, running: reload)
          storage(creating: false)
        end
        return :unchanged
      end
      raise Error, "Guest status exists without a matching definition." if current

      raise Error, "Tracked VM missing. Inspect Talos and local state." if tracked || start || reload

      capacity(guests + [vm])
      storage
      @driver.preview(vm, &authorize)
      :create
    rescue KeyError, NoMethodError, TypeError, ArgumentError
      raise Error, "Unrecognized host configuration or capacity data."
    end

    def instance_id
      return "#{@p[:name]}-001" unless @owner

      raise Error, "Invalid Vagrant ownership ID." unless @owner.match?(/\A[0-9a-f]{32}\z/)

      target = [@driver.node, @p[:hostname], @p[:name], @owner].join("\0")
      "vagrant-#{Digest::SHA256.hexdigest(target)}"
    end

    def memory_mib
      values = @p.values_at(:memory_gib, :memory_mib).compact
      unless values.size == 1 && values.first.is_a?(Integer) && values.first.positive?
        raise Error, "Set exactly one positive integer memory_gib or memory_mib."
      end

      @p[:memory_mib] || @p[:memory_gib] * 1024
    end

    def memory_size
      mib = memory_mib
      (mib % 1024).zero? ? "#{mib / 1024}GiB" : "#{mib}MiB"
    end

    def definition
      %i[name hostname pool library link image].each { |k| identifier(k) }
      %i[cpu disk_gib cpu_budget memory_budget_gib disk_budget_gib].each do |k|
        raise Error, "Set #{k} to a positive integer." unless @p[k].is_a?(Integer) && @p[k].positive?
      end
      raise Error, "Set a pinned sha256 digest." unless @p[:digest].to_s.match?(/\Asha256:[a-f0-9]{64}\z/)
      raise Error, "Set the expected pool mount." unless @p[:mount].to_s.match?(%r{\A/[\w./-]+\z})
      raise Error, "Set cloud-init user_data." unless @p[:user_data].is_a?(String) && !@p[:user_data].strip.empty?

      image = { "library" => @p[:library], "file" => @p[:image], "digest" => @p[:digest] }
      name = @p[:name]
      {
        "apiVersion" => "v1alpha1", "kind" => "VirtualMachineConfig", "name" => name,
        "powerState" => "running", "cpu" => { "count" => @p[:cpu] },
        "memory" => { "size" => memory_size }, "firmware" => { "type" => "uefi" },
        "console" => { "serial" => { "enabled" => true } },
        "networking" => { "interfaces" => [{ "name" => "lan", "link" => @p[:link] }] },
        "disks" => [{ "name" => "root", "pool" => @p[:pool], "size" => "#{@p[:disk_gib]}GiB",
                      "bootOrder" => 1, "provision" => { "fromImage" => image } }],
        "guest" => { "cloudInit" => { "pool" => @p[:pool], "userData" => @p[:user_data],
                                    "metaData" => "instance-id: #{instance_id}\nlocal-hostname: #{name}\n" } }
      }
    end

    private

    # Talos 1.15 skips publishing "persistent" when booting solely from
    # STATE. Only accept the original active revision in that case. A
    # subsequent try-mode change can also leave active as the only record.
    def machine_configuration
      records = Driver.documents(@driver.read("get", "machineconfig", "-o", "yaml"))
      ids = records.map { |r| r.dig("metadata", "id") }
      unless ids == ["v1alpha1"] || ids.sort == %w[persistent v1alpha1]
        raise Error, "Unexpected machine configuration resources."
      end

      active = records.fetch(ids.index("v1alpha1"))
      raw = active["spec"]
      raise Error, "Missing active configuration." unless raw.is_a?(String) && !raw.strip.empty?

      if records.size == 1
        raise Error, "Cannot verify saved configuration after a runtime change." unless active.dig("metadata", "version") == 1
      elsif records.fetch(ids.index("persistent"))["spec"] != raw
        raise Error, "Active and saved configurations differ. Resolve pending Talos changes first."
      end
      raw
    rescue TypeError, ArgumentError
      raise Error, "Invalid machine configuration metadata."
    end

    def identifier(key)
      value = @p[key]
      raise Error, "Invalid #{key}." unless value.is_a?(String) && value.match?(/\A[a-zA-Z0-9][\w.-]*\z/)
    end

    def spec(kind, id)
      docs = Driver.documents(@driver.read("get", kind, id, "-o", "yaml"))
      raise Error, "Expected one Talos resource." unless docs.size == 1

      docs.first.fetch("spec")
    end

    def gib(size)
      raise Error, "Expected allocations in whole GiB." unless size.match?(/\A[1-9]\d*GiB\z/)

      size.to_i
    end

    def capacity(guests, running: false)
      cpu = guests.sum { |vm| vm.fetch("cpu").fetch("count") }
      ram = guests.sum do |vm|
        size = vm.fetch("memory").fetch("size")
        size.match?(/\A[1-9]\d*MiB\z/) ? size.to_i : gib(size) * 1024
      end
      disks = guests.flat_map { |vm| vm.fetch("disks") }.select { |disk| disk.fetch("pool") == @p[:pool] }
      raise Error, "Configured CPU budget exceeded." if cpu > @p[:cpu_budget]
      raise Error, "Configured RAM budget exceeded." if ram > @p[:memory_budget_gib] * 1024
      raise Error, "Configured pool budget exceeded." if disks.sum { |d| gib(d.fetch("size")) } > @p[:disk_budget_gib]

      mib = 1024**2
      group = "/sys/fs/cgroup/virtualmachines.partition/memory."
      limit = @driver.read("read", group + "max").strip
      unless limit == "max"
        ceiling = Integer(limit, 10)
        raise Error, "Invalid VM cgroup counters." if ceiling.negative?
        if (ram + 512) * mib > ceiling
          raise Error, "VM cgroup limit #{ceiling / mib} MiB cannot fit #{ram} MiB configured RAM plus 512 MiB."
        end
      end

      # Reload checks the fixed limits first. Check headroom after the VM releases its RAM.
      return if running

      needed = (memory_mib + 512) * mib
      available = @driver.read("read", "/proc/meminfo")[/^MemAvailable:\s+(\d+) kB/, 1]
      raise Error, "Insufficient host RAM." unless available && available.to_i * 1024 >= needed
      return unless ceiling

      used = Integer(@driver.read("read", group + "current"), 10)
      raise Error, "Invalid VM cgroup counters." if used.negative?

      free = ceiling - used
      return if free >= needed

      # Keep 256 MiB immediately available even when clean pages look reclaimable.
      credit = free >= 256 * mib ? cache_allowance(group, used) : 0
      return if free + credit >= needed

      if @p[:allow_extended_cache_credit] == true && free >= 0 && (ram + 768) * mib <= ceiling
        return if extended_cache_fits?(group, ceiling, used, needed)
      end

      raise Error, "Insufficient VM cgroup headroom. Free #{free / mib} MiB, cache credit #{credit / mib} MiB, " \
                   "need #{needed / mib} MiB including overhead (minimum 256 MiB free)."
    end

    def counters(path)
      @driver.read("read", path).lines.each_with_object({}) do |line, result|
        key, value, extra = line.split
        if extra || !value&.match?(/\A\d+\z/) || result.key?(key)
          raise Error, "Invalid cgroup statistic."
        end

        result[key] = value.to_i
      end
    end

    def clean_cache(group, used)
      stats = counters(group + "stat")
      inactive = [stats.fetch("inactive_file"), stats.fetch("file"), used].min
      excluded = %w[file_dirty file_writeback file_mapped shmem unevictable].sum { |k| stats.fetch(k) }
      [inactive - excluded, 0].max
    end

    def cache_allowance(group, used)
      [clean_cache(group, used) / 2, 1024**3].min
    end

    # Estimate only. Never trigger reclaim or change host limits.
    def extended_cache_fits?(group, ceiling, used, needed)
      mib = 1024**2
      reserve = 256 * mib
      cap = 1536 * mib
      return false if ceiling - used + cap < needed + reserve

      before = pressure_snapshot(group, ceiling)
      cache = clean_cache(group, used)
      sleep 1
      current = Integer(@driver.read("read", group + "current"), 10)
      return false unless current.between?(0, ceiling)

      cache = [cache, clean_cache(group, current)].min
      unless pressure_snapshot(group, ceiling) == before
        raise Error, "VM memory events or pressure changed during sampling. Retry when idle."
      end

      free = ceiling - [used, current].max
      free + [cache * 2 / 3, cap].min >= needed + reserve
    end

    def pressure_snapshot(group, ceiling)
      limit = @driver.read("read", group + "max").strip
      high = @driver.read("read", group + "high").strip
      unless limit == ceiling.to_s && (high == "max" || Integer(high, 10) >= ceiling)
        raise Error, "VM memory limit changed or a lower throttle threshold is configured."
      end

      events = counters(group + "events")
      if events.fetch("oom").positive? || events.fetch("oom_kill").positive?
        raise Error, "VM cgroup has recorded an OOM. Inspect before using extra cache credit."
      end

      totals = {}
      @driver.read("read", group + "pressure").each_line do |line|
        match = line.chomp.match(/\A(some|full) avg10=0\.00 avg60=0\.00 avg300=0\.00 total=(\d+)\z/)
        raise Error, "VM memory pressure is elevated or unavailable." unless match && !totals.key?(match[1])

        totals[match[1]] = match[2]
      end
      [events.fetch("max"), events.fetch("high"), totals.fetch("some"), totals.fetch("full")]
    end

    def storage(creating: true)
      pool = spec("storagepoolstatuses", @p[:pool])
      mount = @p[:mount]
      rows = @driver.read("mounts").lines.map(&:split).select { |row| row.last == mount }
      unless pool["phase"] == "ready" && (pool.fetch("targetPath") + "/").start_with?(mount + "/") && rows.size == 1
        raise Error, "Check storage pool readiness and mount."
      end
      raise Error, "Insufficient free space." unless Float(rows.first.fetch(4)) >= ((creating ? @p[:disk_gib] : 0) + 1) * 1.074

      files = @driver.read("hv", "storage-pool", "list", @p[:pool]).lines.map(&:split)
      raise Error, "Invalid pool listing." unless files.shift&.take(2) == %w[NODE NAME]
      unless creating
        raise Error, "Root disk missing." unless files.any? { |row| row.fetch(1) == "#{@p[:name]}__root.img" }

        return
      end
      if files.any? { |row| row.fetch(1).start_with?("#{@p[:name]}__") }
        raise Error, "A retained disk exists for this name."
      end

      images = @driver.read("hv", "content-library", "list", @p[:library])
      unless images.lines.any? { |line| line.split[1, 2] == @p.values_at(:digest, :image) }
        raise Error, "Pinned image missing from content library."
      end
    end
  end
end
