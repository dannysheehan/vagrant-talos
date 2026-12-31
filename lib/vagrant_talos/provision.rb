# frozen_string_literal: true

require "vagrant/action/builtin/provision"

module VagrantTalos
  # Vagrant owns selection, ordering, run modes and the per-machine sentinel.
  class Provision < Vagrant::Action::Builtin::Provision
    def self.validate!(machine)
      vm = machine.config.vm
      raise Driver::Error, "Set config.vm.communicator = :talos for shell provisioning." unless vm.communicator == :talos

      vm.provisioners.each do |entry|
        raise Driver::Error, "Only shell provisioners are supported." unless entry.type == :shell

        config = entry.config
        if config.remote? || config.upload_path || config.reboot || config.reset
          raise Driver::Error, "Use inline or local shell scripts without upload_path, reboot or reset."
        end
      end
    end

    def run_provisioner(env)
      env[:machine].provider.with_shell(env[:provisioner].config) { super }
    end
  end
end
