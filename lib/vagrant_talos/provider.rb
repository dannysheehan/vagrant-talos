# frozen_string_literal: true

require_relative "planner"

module VagrantTalos
  class QueryError < Vagrant::Errors::VagrantError
    def error_message
      @extra_data[:reason]
    end
  end

  class Provider < Vagrant.plugin("2", :provider)
    def initialize(machine)
      @machine = machine
    end

    def planner
      Planner.new(Driver.from_env, @machine.provider_config.settings)
    end

    def state
      guest = planner.status
      return Vagrant::MachineState.new(:not_created, "not created", "No matching VM status.") unless guest

      _, power, stage = guest
      id = { "running" => :running, "stopped" => :poweroff }.fetch(power, :unknown)
      Vagrant::MachineState.new(id, "#{power} (#{stage})", "Observed Talos status. No ownership claimed.")
    rescue Driver::Error => e
      raise QueryError.new(reason: e.message)
    end
  end
end
