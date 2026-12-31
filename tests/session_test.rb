# frozen_string_literal: true

require "minitest/autorun"
require_relative "../lib/vagrant_talos/session"

class SessionTest < Minitest::Test
  def setup
    settings = { name: "demo", ssh_cidr: "192.0.2.0/24" }
    machine = Struct.new(:provider_config).new(Struct.new(:settings).new(settings))
    @driver = Struct.new(:line) do
      def serial(_name)
        line
      end
    end.new
    @session = VagrantTalos::Session.new(machine, @driver, "vagrant-example")
    @key = Base64.strict_encode64([11].pack("N") + "ssh-ed25519" + [32].pack("N") + "k" * 32)
  end

  def identity(line)
    @driver.line = line
    @session.identity
  end

  def test_matches_only_this_instance
    assert_equal ["192.0.2.8", @key], identity("VT-SSH vagrant-example 192.0.2.8 #{@key}\n")
    ["VT-SSH old 192.0.2.8 #{@key}", "VT-SSH vagrant-example 198.51.100.4 #{@key}",
     "VT-SSH vagrant-example 192.0.2.8 AAAABBBB", "unrelated logs"].each do |log|
      assert_raises(VagrantTalos::Driver::Error) { identity(log) }
    end
  end

  def test_serial_carriage_return_escaping
    marker = "VT-SSH vagrant-example 192.0.2.8 #{@key}"
    assert_equal ["192.0.2.8", @key], identity(marker + "\\x0d\n")
    assert_raises(VagrantTalos::Driver::Error) { identity(marker + "\\x0dextra") }
  end

  def test_reject_unsafe_upload_before_contacting_guest
    ["../escape", "/tmp/../test", "/tmp/x;true", "/tmp/a b", ""].each do |path|
      assert_raises(VagrantTalos::Driver::Error) { @session.upload(__FILE__, path) }
    end
    assert_raises(VagrantTalos::Driver::Error) { @session.upload(__dir__, "/tmp/test") }
  end

  def test_no_ssh_option_override
    assert_raises(VagrantTalos::Driver::Error) { @session.connect(ssh_opts: { plain_mode: true }) }
    assert_raises(VagrantTalos::Driver::Error) { @session.connect(ssh_opts: { extra_args: ["-v"] }) }
  end
end
