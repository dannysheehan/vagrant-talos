# frozen_string_literal: true

require "open3"
require "yaml"
require "date"
require "tempfile"

module VagrantTalos
  class Driver
    class Error < StandardError; end

    def self.from_env
      new(ENV["TALOSCTL"], ENV["TALOSCONFIG"], ENV["TALOS_NODE"])
    end

    def initialize(binary, config, node)
      unless [binary, config].all? { |arg| arg.is_a?(String) && arg.start_with?("/") } &&
             node.is_a?(String) && node.match?(/\A[a-zA-Z0-9][a-zA-Z0-9.-]*\z/)
        raise Error, "Set absolute TALOSCTL and TALOSCONFIG paths and one TALOS_NODE hostname or IPv4 address."
      end

      @command = [binary, "--talosconfig", config, "--nodes", node]
    end

    def inventory
      self.class.parse(read("get", "virtualmachinestatuses", "-o", "yaml"))
    end

    def self.documents(text)
      text.split(/^---[ \t]*\r?$/).reject { |doc| doc.strip.empty? }.map do |doc|
        item = YAML.safe_load(doc, permitted_classes: [Date, Time])
        raise Error, "Invalid Talos document." unless item.is_a?(Hash)

        item
      end
    rescue Psych::Exception
      raise Error, "Invalid Talos YAML."
    end

    def self.parse(text)
      rows = documents(text).map do |item|
        spec = item.fetch("spec")
        raise Error, "Invalid VM status." unless spec.is_a?(Hash)

        fields = [item.dig("metadata", "id"), spec.fetch("powerState", "unknown"), spec.fetch("stage", "unknown")]
        unless fields.all? { |s| s.is_a?(String) && s.match?(/\A[\w.-]+\z/) }
          raise Error, "Invalid VM status fields."
        end
        fields
      end
      raise Error, "Duplicate VM status." unless rows.map(&:first).uniq.size == rows.size

      rows
    rescue KeyError, TypeError
      raise Error, "Invalid VM status."
    end

    def read(*args)
      raise Error, "Unsupported query." unless %w[get read mounts].include?(args.first) ||
                                               [%w[hv storage-pool list], %w[hv content-library list]].include?(args.take(3))

      output, _, result = Open3.capture3(*@command, *args)
      raise Error, "Talos query failed. Check connectivity and access." unless result.success?

      output
    rescue SystemCallError, ArgumentError
      raise Error, "Unable to run talosctl."
    end

    def preview(vm)
      Tempfile.create(["talos-preview", ".yaml"]) do |file|
        file.write(YAML.dump(vm))
        file.flush
        # Both streams contain parts of the diff, including private configuration.
        output, result = Open3.capture2e(*@command, "patch", "machineconfig", "--mode=no-reboot",
                                        "--dry-run", "--patch", "@#{file.path}")
        raise Error, "Talos rejected the preview." unless result.success?

        lines = output.lines.reject { |line| ["--- a", "+++ b"].include?(line.chomp) }
        added = lines.grep(/^\+/).map { |line| line[1..] }.join
        unless lines.grep(/^-/).empty? && Driver.documents(added) == [vm]
          raise Error, "Preview differs from the requested VM. Review host configuration."
        end
      end
    rescue SystemCallError, ArgumentError
      raise Error, "Cannot generate a Talos preview."
    end
  end
end
