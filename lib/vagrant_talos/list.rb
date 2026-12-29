# frozen_string_literal: true

require_relative "driver"

module VagrantTalos
  class List < Vagrant.plugin("2", :command)
    def self.synopsis
      "List native VM status on a Talos host"
    end

    def execute
      unless @argv.empty?
        @env.ui.info("Usage: vagrant talos-list (set TALOSCTL, TALOSCONFIG and TALOS_NODE)")
        return @argv == ["--help"] ? 0 : 1
      end

      driver = Driver.new(ENV.fetch("TALOSCTL"), ENV.fetch("TALOSCONFIG"), ENV.fetch("TALOS_NODE"))
      guests = driver.inventory
      @env.ui.info("NAME  POWER  STAGE")
      guests.each { |row| @env.ui.info(row.join("  ")) }
      0
    rescue Driver::Error, KeyError
      @env.ui.error("Check TALOSCTL, TALOSCONFIG, TALOS_NODE and access to the host.")
      1
    end
  end
end
