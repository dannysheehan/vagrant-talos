# frozen_string_literal: true

module VagrantTalos
  # The built-in upload command calls the communicator directly. Route it
  # through the provider to enforce the same ownership checks as SSH.
  class Communicator < Vagrant.plugin("2", :communicator)
    def initialize(machine)
      super
      @machine = machine
    end

    def upload(from, to)
      @machine.action(:talos_upload, source_file: from, guest_path: to)
    end

    def download(_from, _to)
      raise QueryError.new(reason: "Downloads are unsupported.")
    end
  end
end
