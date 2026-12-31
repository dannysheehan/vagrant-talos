# frozen_string_literal: true

require_relative "planner"

module VagrantTalos
  class Plan < Vagrant.plugin("2", :command)
    def self.synopsis
      "Preview one native Talos VM without applying changes"
    end

    def execute
      if @argv.size > 1 || @argv.any? { |arg| arg.start_with?("-") }
        @env.ui.info("Usage: vagrant talos-plan [machine]")
        return @argv == ["--help"] ? 0 : 1
      end

      with_target_vms(@argv, provider: :talos, single_target: true) do |machine|
        planner = machine.provider.planner
        result = planner.plan(tracked: !machine.id.nil?)
        p = machine.provider_config.settings
        machine.ui.info("#{result}: #{p[:name]} on #{p[:hostname]}, #{p[:cpu]} vCPU, " \
                        "#{planner.memory_size} RAM, #{p[:disk_gib]} GiB disk on #{p[:pool]}. No changes applied.")
      end
      0
    rescue Driver::Error => e
      @env.ui.error(e.message)
      1
    end
  end
end
