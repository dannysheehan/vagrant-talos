# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "ostruct"
require_relative "../lib/vagrant_talos/transfer"
require_relative "../lib/vagrant_talos/session"

class TransferTest < Minitest::Test
  Transfer = VagrantTalos::Transfer
  Error = VagrantTalos::Driver::Error

  def setup
    @root = Dir.mktmpdir
    @folders = { default: { hostpath: ".", guestpath: "/vagrant" } }
    @machine = OpenStruct.new(env: OpenStruct.new(root_path: @root),
                              config: OpenStruct.new(vm: OpenStruct.new(synced_folders: @folders)))
    Dir.mkdir(File.join(@root, "data"))
    File.write(File.join(@root, "example"), "content")
    @session = Minitest::Mock.new
  end

  def teardown
    FileUtils.remove_entry_secure(@root)
  end

  def test_implicit_and_disabled_folders_are_skipped
    @folders[:off] = { disabled: true, type: :rsync }
    assert_empty Transfer.folders(@machine)
  end

  def test_explicit_sync_and_exclusions
    @folders[:share] = { type: :rsync, hostpath: "data", guestpath: "/tmp/share", rsync__exclude: "private" }
    @session.expect(:sync, true, [File.join(@root, "data"), "/tmp/share", ["private"]])
    Transfer.folders(@machine).fetch(0).run(@session)
    @session.verify
    @folders[:share][:rsync__args] = ["--delete"]
    assert_raises(Error) { Transfer.folders(@machine) }
  end

  def test_directory_destination_slash_and_contents
    [["data", "/tmp/", "/tmp/data"], ["data/.", "/tmp/", "/tmp/"], ["data", "/tmp/config", "/tmp/config"]].each do |source, dest, expected|
      @session.expect(:sync, true, [File.join(@root, "data"), expected, []])
      Transfer.new(@machine, source, dest).run(@session)
    end
    @session.verify
  end

  def test_unsafe_paths_and_invalid_sources
    ["", "/", "relative", "/tmp/..", "/tmp/./x", "/tmp//x", "/tmp/x;id", "/tmp/$(id)"].each do |dest|
      assert_raises(Error) { Transfer.new(@machine, "example", dest) }
    end
    File.symlink("example", File.join(@root, "link"))
    %w[missing link].each { |src| assert_raises(Error) { Transfer.new(@machine, src, "/tmp/file") } }
    assert_raises(Error) { Transfer.new(@machine, "example", "/tmp/file", folder: true) }
  end

  def test_transport_preserves_pinning_and_does_not_enable_deletion
    session = VagrantTalos::Session.allocate
    session.define_singleton_method(:connection) do
      [["-o", "StrictHostKeyChecking=yes", "-i", "/a b/c'd"], "ubuntu@192.0.2.1"]
    end
    session.define_singleton_method(:system) { |*args| @argv = args }
    session.sync("/local data", "/tmp/share", ["--delete"])
    args = session.instance_variable_get(:@argv)
    assert_equal "rsync", args.first
    assert_includes args, "--exclude=--delete"
    refute_includes args, "--delete"
    assert_includes args, "--no-links"
    transport = args.fetch(args.index("-e") + 1)
    assert_includes transport, "StrictHostKeyChecking=yes"
    assert_includes transport, "'/a b/c''d'"
    assert_equal ["--", "/local data/", "ubuntu@192.0.2.1:/tmp/share/"], args.last(3)
  end
end
