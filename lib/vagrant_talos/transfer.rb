# frozen_string_literal: true

require_relative "driver"

module VagrantTalos
  class Transfer
    Error = Driver::Error
    OPTIONS = %i[hostpath guestpath disabled type rsync__exclude].freeze

    def self.folders(machine)
      machine.config.vm.synced_folders.values.filter_map do |folder|
        next if folder[:disabled]
        # Never transfer Vagrant's implicit project root.
        next if !folder[:type] && folder[:hostpath] == "." && folder[:guestpath] == "/vagrant"

        unless folder[:type] == :rsync && (folder.keys - OPTIONS).empty?
          raise Error, "Use explicit rsync folders with optional rsync__exclude only."
        end

        new(machine, folder[:hostpath], folder[:guestpath], folder[:rsync__exclude], folder: true)
      end
    end

    def self.file(machine, config)
      new(machine, config.source, config.destination)
    end

    def initialize(machine, source, destination, exclusions = nil, folder: false)
      @source = File.expand_path(source, machine.env.root_path)
      @destination = destination.to_s
      @exclusions = Array(exclusions)
      unless @destination.match?(%r{\A/[\w.-]+(?:/[\w.-]+)*/?\z}) &&
             (@destination.split("/") & %w[. ..]).empty?
        raise Error, "Use a simple absolute guest destination without dot segments."
      end
      @directory = File.directory?(@source)
      if File.symlink?(@source) || !(@directory || (!folder && File.file?(@source)))
        raise Error, "Expected a local directory or regular file, not a symlink."
      end
      if @directory && !folder && @destination.end_with?("/") && !source.to_s.end_with?(".")
        name = File.basename(@source)
        raise Error, "Use a simple directory name." unless name.match?(/\A[\w.-]+\z/)

        @destination += name
      end
      unless @exclusions.all? { |pattern| pattern.is_a?(String) && !pattern.empty? && !pattern.include?("\0") }
        raise Error, "Use strings for rsync__exclude."
      end
    end

    def run(session)
      if @directory
        session.sync(@source, @destination, @exclusions)
      else
        session.upload(@source, @destination, batch: true)
      end
    end
  end
end
