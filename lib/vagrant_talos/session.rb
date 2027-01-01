# frozen_string_literal: true

require "securerandom"
require "ipaddr"
require "base64"
require_relative "driver"

module VagrantTalos
  class Session
    Error = Driver::Error

    def initialize(machine, driver, instance_id)
      @machine = machine
      @driver = driver
      @instance_id = instance_id
      @p = machine.provider_config.settings
    end

    class PendingIdentity < Error; end

    def wait_for_guest
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 180
      loop do
        begin
          result = remote("true")
          break if result.zero?
          raise Error, "SSH readiness check failed." unless result == 255
        rescue PendingIdentity
          # The per-boot serial marker may not exist yet.
        end
        raise Error, "Timed out waiting for verified SSH." if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

        sleep 2
      end
      return if remote("timeout 180 cloud-init status --wait").zero?

      raise Error, "Cloud-init did not finish successfully. Check the guest before retrying."
    end

    def with_script
      dir = "/tmp/vagrant-talos-#{SecureRandom.hex(16)}"
      raise Error, "Cannot create private guest directory." unless remote("mkdir -m 700 #{dir}").zero?

      begin
        yield "#{dir}/script"
      ensure
        unless remote("rm -f #{dir}/script && rmdir #{dir}").zero?
          @machine.ui.warn("Could not remove guest script directory #{dir}.")
        end
      end
    end

    def execute(command, sudo: false, &output)
      status = remote(command, sudo: sudo, &output)
      raise Error, "Shell provisioning failed (exit #{status})." unless status.zero?

      status
    end

    # Supply the script invocation on stdin so environment values and
    # arguments do not appear in the local SSH process command line.
    def remote(command, sudo: false)
      args, target = connection
      shell = sudo ? "sudo -n -- /bin/sh -s" : "/bin/sh -s"
      Open3.popen3("ssh", "-T", "-o", "BatchMode=yes", *args, target, shell) do |input, out, err, child|
        input.puts(command)
        input.close
        streams = { out => :stdout, err => :stderr }
        until streams.empty?
          IO.select(streams.keys).first.each do |stream|
            data = stream.read_nonblock(16_384, exception: false)
            if data.nil?
              streams.delete(stream)
            elsif data != :wait_readable && block_given?
              yield streams.fetch(stream), data
            end
          end
        end
        child.value.exitstatus || 1
      end
    end

    def connect(env)
      opts = env[:ssh_opts] || {}
      if opts[:plain_mode] || !Array(opts[:extra_args]).empty?
        raise Error, "Plain SSH and additional options are unsupported."
      end
      args, target = connection
      args.unshift("ssh")
      args << "-t" if env[:tty]
      args << target
      if env[:ssh_run_command]
        system(*args, env[:ssh_run_command])
        env[:ssh_run_exit_status] = $?.exitstatus || 1
      else
        exec(*args)
      end
    end

    def upload(from, to, batch: false)
      source = File.expand_path(from)
      unless File.file?(source) && to.to_s.match?(%r{\A/?[\w.-]+(?:/[\w.-]+)*/?\z}) &&
             !to.split("/").any? { |part| %w[. ..].include?(part) }
        raise Error, "Upload requires one file and a simple guest file path."
      end

      args, target = connection
      args.unshift("-B") if batch
      ok = system("scp", "-s", *args, "--", source, "#{target}:#{to}")
      raise Error, "SFTP upload failed." unless ok
    end

    def sync(source, destination, exclusions)
      args, target = connection
      # rsync parses -e itself. Quote every argument, doubling embedded single quotes.
      transport = ["ssh", "-o", "BatchMode=yes", *args].map { |arg| "'#{arg.gsub("'") { "''" }}'" }.join(" ")
      filters = [".git", ".vagrant", *exclusions].map { |pattern| "--exclude=#{pattern}" }
      ok = system("rsync", "-rt", "--no-links", *filters, "-e", transport, "--",
                  "#{source}/", "#{target}:#{destination.delete_suffix('/')}/")
      raise Error, "Rsync failed. Check rsync on both hosts and guest write permissions." unless ok
    end

    def connection
      user, key = @p.values_at(:ssh_user, :ssh_key)
      unless user.to_s.match?(/\A[a-z_][a-z0-9_-]*\z/) && key.to_s.start_with?("/") && File.file?(key)
        raise Error, "Set ssh_user and an absolute ssh_key path."
      end
      ip, host_key = identity
      known = @machine.data_dir.join("talos_known_hosts")
      entry = "#{ip} ssh-ed25519 #{host_key}\n"
      if known.symlink? || (known.exist? && known.read != entry)
        raise Error, "SSH address or key changed. Verify the guest before reconnecting."
      end
      File.open(known, "wx", 0o600) { |f| f.write(entry) } unless known.exist?

      args = ["-F", "/dev/null", "-o", "StrictHostKeyChecking=yes",
              "-o", "GlobalKnownHostsFile=/dev/null", "-o", "UserKnownHostsFile=\"#{known}\"",
              "-o", "IdentitiesOnly=yes", "-o", "PasswordAuthentication=no",
              "-o", "KbdInteractiveAuthentication=no", "-o", "ConnectTimeout=10", "-i", key]
      [args, "#{user}@#{ip}"]
    end

    def identity
      prefix = @p[:ssh_cidr].to_s
      raise Error, "Set ssh_cidr for the guest network." unless prefix.match?(%r{\A[0-9.]+/\d+\z})

      subnet = IPAddr.new(prefix)
      log = @driver.serial(@p[:name])
      marker = Regexp.escape(@instance_id)
      # talosctl can render a serial carriage return as the literal text \x0d.
      pair = log.scan(/VT-SSH #{marker} ([0-9.]+) (AAAA[A-Za-z0-9+\/=]+)(?:\\x0[dD])?(?=\s|\z)/).last
      raise PendingIdentity, "No matching SSH identity on the VM console. Wait for cloud-init." unless pair

      address = IPAddr.new(pair.first)
      unless address.ipv4? && subnet.include?(address) && address.to_s == pair.first
        raise Error, "Guest address outside ssh_cidr."
      end
      blob = Base64.strict_decode64(pair.last)
      unless blob.bytesize == 51 && blob.start_with?("\x00\x00\x00\x0bssh-ed25519\x00\x00\x00\x20")
        raise Error, "Invalid Ed25519 host key."
      end

      pair
    rescue ArgumentError
      raise Error, "Invalid SSH address, subnet or host key."
    end
  end
end
