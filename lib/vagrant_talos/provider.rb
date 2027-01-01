# frozen_string_literal: true

require "securerandom"
require_relative "planner"
require_relative "session"
require_relative "provision"

module VagrantTalos
  class QueryError < Vagrant::Errors::VagrantError
    def error_message
      @extra_data[:reason]
    end
  end

  class Provider < Vagrant.plugin("2", :provider)
    Error = Driver::Error

    def initialize(machine)
      super
      @machine = machine
    end

    def planner
      settings = @machine.provider_config.settings
      Planner.new(Driver.from_env(node: settings[:node]), settings, @machine.id || "0" * 32)
    end

    def state
      guest = planner.status
      unless guest
        # Vagrant clears its ID and machine directory on :not_created.
        return Vagrant::MachineState.new(:unknown, "missing", "Check the owned VM on Talos.") if @machine.id

        return Vagrant::MachineState.new(:not_created, "not created", "No matching VM status.")
      end

      _, power, stage = guest
      id = { "running" => :running, "stopped" => :poweroff }.fetch(power, :unknown)
      Vagrant::MachineState.new(id, "#{power} (#{stage})", "Observed Talos status. Ownership checked before actions.")
    rescue Error => e
      raise QueryError.new(reason: e.message)
    end

    def action(name)
      return unless %i[up halt reload provision destroy ssh ssh_run talos_upload talos_rsync].include?(name)

      lambda do |env|
        @settings = @machine.provider_config.settings
        @driver = Driver.from_env(node: @settings[:node])
        @name = @settings[:name]
        @plan = Planner.new(@driver, @settings, @machine.id)
        case name
        when :up, :reload, :provision
          lifecycle(name, env)
        when :talos_rsync
          folders = Transfer.folders(@machine)
          raise Error, "No enabled rsync folders." if folders.empty?

          sync_folders(folders)
        when :halt then halt
        when :destroy then destroy(env)
        when :ssh, :ssh_run, :talos_upload
          require_running!

          session = Session.new(@machine, @driver, @plan.instance_id)
          if name == :talos_upload
            session.upload(env.fetch(:source_file), env.fetch(:guest_path))
          else
            session.connect(env)
          end
        end
        env
      rescue Error => e
        raise QueryError.new(reason: e.message)
      rescue KeyError, NoMethodError, ArgumentError, TypeError, SystemCallError
        raise QueryError.new(reason: "Unexpected local or Talos state. Inspect the VM before retrying.")
      end
    end

    # The native shell provisioner asks for a username. Only expose it
    # inside the verified session, never enable the default SSH transport.
    def ssh_info
      { username: @settings[:ssh_user] } if @provisioning
    end

    def verified_session
      require_running!
      session = Session.new(@machine, @driver, @plan.instance_id)
      session.wait_for_guest
      require_running!
      session
    end

    def with_shell(config)
      session = verified_session
      session.with_script do |path|
        config.upload_path = path
        @provisioning = true
        @machine.communicate.with_script(session, path) { yield }
      ensure
        @provisioning = false
        config.upload_path = nil
      end
    end

    private

    def require_running!
      raise Error, "Start the VM first." unless owned! == "running"
    end

    def sync_folders(folders)
      return if folders.empty?

      session = verified_session
      folders.each { |folder| folder.run(session) }
      @machine.ui.info("Synced #{folders.length} rsync folder(s).")
    end

    def lifecycle(name, env)
      folders = name == :provision ? [] : Transfer.folders(@machine)
      boot = lambda do |_env|
        case name
        when :provision then require_running!
        when :up then up
        when :reload
          @plan.plan(reload: true) if owned! == "running"
          halt
          up
        end
        sync_folders(folders)
      end
      return boot.call(env) if @machine.config.vm.provisioners.empty? || env[:provision_enabled] == false

      # Vagrant can unlink another ID's provision marker before invoking
      # the boot action. Check ownership first, including failed requests.
      owned! if @machine.id
      Provision.validate!(@machine)
      Provision.new(boot, env).call(env)
    end

    def matches
      @plan.guests.select { |vm| vm.fetch("name") == @name }
    end

    def owned!
      raise Error, "No local ownership record. Refusing adoption." unless @machine.id

      status = @plan.status
      unless matches == [@plan.definition]
        raise Error, "Ownership or definition mismatch. Check the target and Vagrantfile."
      end
      unless status && status.last == "ready" && %w[running stopped].include?(status[1])
        raise Error, "VM status is missing or transitioning. Wait and check Talos."
      end

      status[1]
    end

    def up
      if @machine.id
        return if owned! == "running"

        @plan.plan(start: true)
        raise Error, "Power changed during preflight." unless owned! == "stopped"

        @driver.power(@name, :running)
      else
        owner = SecureRandom.hex(16)
        @plan = Planner.new(@driver, @settings, owner)
        result = @plan.plan do
          raise Error, "VM appeared during preview." if @plan.status || !matches.empty?

          # Persist before sending a request whose result could be lost.
          @machine.id = owner
          true
        end
        raise Error, "Refusing adoption." unless result == :create
      end
      wait("running")
      @machine.ui.info("VM running. Allow cloud-init to finish before SSH.")
    end

    def halt
      return if owned! == "stopped"

      @driver.power(@name, :stopped)
      wait("stopped")
      @machine.ui.info("Gracefully stopped. Talos may restart this VM at host reboot.")
    end

    def destroy(env)
      raise Error, "Run vagrant halt before destroy." unless owned! == "stopped"

      unless env[:force_confirm_destroy]
        answer = @machine.ui.ask("Remove stopped VM #{@name} and keep its disks? [y/N]")
        return unless %w[y yes].include?(answer.to_s.strip.downcase)
      end
      @driver.preview(@plan.definition, remove: true) do
        raise Error, "VM restarted during preview." unless owned! == "stopped"

        true
      end
      wait("absent")
      @machine.id = nil
      @machine.ui.info("Removed VM definition. Disks retained. Review storage before reusing this name.")
    end

    def wait(target)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 180
      loop do
        status = @plan.status
        if target == "absent"
          return if status.nil? && matches.empty?
        elsif status && status[1..] == [target, "ready"] && owned! == target
          return
        end
        raise Error, "Transition timed out. Inspect Talos before retrying." if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

        sleep 2
      end
    end
  end
end
