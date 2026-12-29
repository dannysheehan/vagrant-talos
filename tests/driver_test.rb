# frozen_string_literal: true

require "minitest/autorun"
require_relative "../lib/vagrant_talos/driver"

class DriverTest < Minitest::Test
  Driver = VagrantTalos::Driver

  def test_inventory
    input = <<~YAML
      metadata: {id: web, created: 2026-01-01T00:00:00Z}
      spec: {powerState: running, stage: ready, extra: private}
      ---
      metadata: {id: build}
      spec: {powerState: stopped}
    YAML
    assert_equal [["web", "running", "ready"], ["build", "stopped", "unknown"]], Driver.parse(input)
    assert_empty Driver.parse("")
  end

  def test_invalid_response
    assert_raises(Driver::Error) { Driver.parse("unexpected: response") }
  end

  def test_client_failure
    driver = Driver.new("/missing/talosctl", "/secure/config", "192.0.2.10")
    assert_raises(Driver::Error) { driver.inventory }
  end

  def test_single_target
    assert_raises(Driver::Error) { Driver.new("/bin/client", "/secure/config", "host1,host2") }
  end
end
