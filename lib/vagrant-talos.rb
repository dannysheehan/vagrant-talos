# frozen_string_literal: true

require "vagrant"

module VagrantTalos
  class Plugin < Vagrant.plugin("2")
    name "vagrant-talos"
    description "Inspect native Talos Hypervisor virtual machines"

    command("talos-list") do
      require_relative "vagrant_talos/list"
      List
    end
  end
end
