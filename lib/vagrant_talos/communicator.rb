# frozen_string_literal: true

module VagrantTalos
  class Communicator < Vagrant.plugin("2", :communicator)
    def initialize(machine)
      super
      @machine = machine
    end

    # Provisioning already holds the machine lock. Avoid nested actions.
    def with_script(session, path)
      @session = session
      @path = path
      yield
    ensure
      @session = @path = nil
    end

    def upload(from, to)
      return @machine.action(:talos_upload, source_file: from, guest_path: to) unless @session

      raise Driver::Error, "Unexpected shell upload path." unless to == @path

      @session.upload(from, to, batch: true)
    end

    def sudo(command, **_options)
      # Vagrant requests a chown even for unprivileged scripts. Our SFTP
      # user already owns this new file in a private directory.
      user = @machine.provider_config.settings[:ssh_user]
      return 0 if @session && command == "chown -R #{user} #{@path}"

      raise Driver::Error, "Unexpected shell ownership request."
    end

    def execute(command, sudo: false, **_options, &output)
      raise Driver::Error, "Shell execution requires a verified provisioning session." unless @session

      @session.execute(command, sudo: sudo, &output)
    end

    def download(_from, _to)
      raise QueryError.new(reason: "Downloads are unsupported.")
    end
  end
end
