# frozen_string_literal: true

require "open3"
require "yaml"
require "date"

module VagrantTalos
  class Driver
    class Error < StandardError; end

    def initialize(binary, config, node)
      raise Error if [binary, config, node].any? { |arg| arg.strip.empty? }
      raise Error if node.include?(",")

      @command = [binary, "--talosconfig", config, "--nodes", node,
                  "get", "virtualmachinestatuses", "-o", "yaml"]
    end

    def inventory
      output, _, result = Open3.capture3(*@command)
      raise Error unless result.success?

      self.class.parse(output)
    rescue SystemCallError
      raise Error
    end

    def self.parse(text)
      text.split(/^---[ \t]*\r?$/).reject { |doc| doc.strip.empty? }.map do |doc|
        item = YAML.safe_load(doc, permitted_classes: [Date, Time])
        raise Error unless item.is_a?(Hash) && item["spec"].is_a?(Hash)

        name = item.dig("metadata", "id")
        raise Error unless name.is_a?(String) && !name.empty?

        [name, item["spec"].fetch("powerState", "unknown"), item["spec"].fetch("stage", "unknown")]
      end
    rescue Psych::Exception, TypeError
      raise Error
    end
  end
end
