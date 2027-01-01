# frozen_string_literal: true

require "vagrant/action/builtin/provision"
require_relative "transfer"

module VagrantTalos
  # Vagrant owns selection, ordering, run modes and the per-machine sentinel.
  class Provision < Vagrant::Action::Builtin::Provision
    def self.validate!(machine)
      vm = machine.config.vm
      raise Driver::Error, "Set config.vm.communicator = :talos for provisioning." unless vm.communicator == :talos

      vm.provisioners.each do |entry|
        if entry.type == :file
          Transfer.file(machine, entry.config)
          next
        end
        raise Driver::Error, "Only shell and file provisioners are supported." unless entry.type == :shell

        config = entry.config
        if config.remote? || config.upload_path || config.reboot || config.reset
          raise Driver::Error, "Use inline or local shell scripts without upload_path, reboot or reset."
        end
      end
    end

    def run_provisioner(env)
      machine = env[:machine]
      config = env[:provisioner].config
      if env[:provisioner_name].to_s == "file"
        # Avoid guest shell expansion and a nested Vagrant action under the machine lock.
        Transfer.file(machine, config).run(machine.provider.verified_session)
      else
        machine.provider.with_shell(config) { super }
      end
    end
  end
end
