# frozen_string_literal: true

require_relative "planner"

module VagrantTalos
  class Config < Vagrant.plugin("2", :config)
    attr_accessor(*Planner::FIELDS)

    def initialize
      super
      Planner::FIELDS.each { |key| public_send("#{key}=", UNSET_VALUE) }
    end

    def finalize!
      Planner::FIELDS.each { |key| public_send("#{key}=", nil) if public_send(key) == UNSET_VALUE }
    end

    def settings
      Planner::FIELDS.to_h { |key| [key, public_send(key)] }
    end
  end
end
