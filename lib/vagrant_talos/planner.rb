# frozen_string_literal: true

require "digest"
require_relative "driver"

module VagrantTalos
  class Planner
    FIELDS = %i[hostname name pool mount library image digest link cpu memory_gib disk_gib
                cpu_budget memory_budget_gib disk_budget_gib user_data ssh_key ssh_user ssh_cidr].freeze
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
      raw = spec("machineconfig", "persistent")
      raise Error, "Missing persistent configuration." unless raw.is_a?(String) && !raw.strip.empty?

      docs = Driver.documents(raw)
      raise Error, "Empty machine configuration." if docs.empty?

      docs.select { |doc| doc["kind"] == "VirtualMachineConfig" }
    end

    def plan(start: false, tracked: false, &authorize)
      vm = definition
      current = status
      guests = self.guests
      existing = guests.select { |guest| guest.fetch("name") == @p[:name] }
      unless existing.empty?
        raise Error, "Existing definition differs. Refusing adoption or replacement." unless existing == [vm]
        raise Error, "Guest status pending." unless current

        if start
          capacity(guests)
          storage(creating: false)
        end
        return :unchanged
      end
      raise Error, "Guest status exists without a matching definition." if current

      raise Error, "Tracked VM missing. Inspect Talos and local state." if tracked || start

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

      target = [ENV.fetch("TALOS_NODE"), @p[:hostname], @p[:name], @owner].join("\0")
      "vagrant-#{Digest::SHA256.hexdigest(target)}"
    end

    def definition
      %i[name hostname pool library link image].each { |k| identifier(k) }
      %i[cpu memory_gib disk_gib cpu_budget memory_budget_gib disk_budget_gib].each do |k|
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
        "memory" => { "size" => "#{@p[:memory_gib]}GiB" }, "firmware" => { "type" => "uefi" },
        "console" => { "serial" => { "enabled" => true } },
        "networking" => { "interfaces" => [{ "name" => "lan", "link" => @p[:link] }] },
        "disks" => [{ "name" => "root", "pool" => @p[:pool], "size" => "#{@p[:disk_gib]}GiB",
                      "bootOrder" => 1, "provision" => { "fromImage" => image } }],
        "guest" => { "cloudInit" => { "pool" => @p[:pool], "userData" => @p[:user_data],
                                    "metaData" => "instance-id: #{instance_id}\nlocal-hostname: #{name}\n" } }
      }
    end

    private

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

    def capacity(guests)
      cpu = guests.sum { |vm| vm.fetch("cpu").fetch("count") }
      ram = guests.sum { |vm| gib(vm.fetch("memory").fetch("size")) }
      disks = guests.flat_map { |vm| vm.fetch("disks") }.select { |disk| disk.fetch("pool") == @p[:pool] }
      raise Error, "Configured CPU budget exceeded." if cpu > @p[:cpu_budget]
      raise Error, "Configured RAM budget exceeded." if ram > @p[:memory_budget_gib]
      raise Error, "Configured pool budget exceeded." if disks.sum { |d| gib(d.fetch("size")) } > @p[:disk_budget_gib]

      needed = (@p[:memory_gib] * 1024 + 512) * 1024**2
      available = @driver.read("read", "/proc/meminfo")[/^MemAvailable:\s+(\d+) kB/, 1]
      raise Error, "Insufficient host RAM." unless available && available.to_i * 1024 >= needed

      group = "/sys/fs/cgroup/virtualmachines.partition/memory."
      limit = @driver.read("read", group + "max").strip
      return if limit == "max"

      used = Integer(@driver.read("read", group + "current"), 10)
      raise Error, "Insufficient VM cgroup headroom." if Integer(limit, 10) - used < needed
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
