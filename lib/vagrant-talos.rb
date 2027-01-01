# frozen_string_literal: true

require "vagrant"
require_relative "vagrant_talos/version"

module VagrantTalos
  class Plugin < Vagrant.plugin("2")
    name "vagrant-talos"
    description "Manage native Talos Hypervisor virtual machines"

    provider(:talos, box_optional: true, defaultable: false) do
      require_relative "vagrant_talos/provider"
      Provider
    end

    communicator(:talos) do
      require_relative "vagrant_talos/communicator"
      Communicator
    end

    config(:talos, :provider) do
      require_relative "vagrant_talos/config"
      Config
    end

    command("talos-rsync") do
      require_relative "vagrant_talos/rsync"
      Rsync
    end

    command("talos-plan") do
      require_relative "vagrant_talos/plan"
      Plan
    end

    command("talos-list") do
      require_relative "vagrant_talos/list"
      List
    end
  end
end
