# frozen_string_literal: true

module VagrantTalos
  class Rsync < Vagrant.plugin("2", :command)
    def self.synopsis
      "Sync explicit rsync folders to one owned Talos guest"
    end

    def execute
      if @argv.size > 1 || @argv.any? { |arg| arg.start_with?("-") }
        @env.ui.info("Usage: vagrant talos-rsync [machine]")
        return @argv == ["--help"] ? 0 : 1
      end

      with_target_vms(@argv, provider: :talos, single_target: true) do |machine|
        machine.action(:talos_rsync)
      end
      0
    end
  end
end
