# frozen_string_literal: true

require_relative "../test_helper"
require "fiddle"

# The credential contract and native buffer ownership, without opening an OS credential store.
class LibraryCredentialStoreTest < PhComposerTestCase
  Store = PhComposer::Library::Connection::CredentialStore
  PROVIDER = "test.hosted"
  CONNECTION = "connection-1"
  WINDOWS_TARGET = "ph-composer/test.hosted/connection-1\0".encode(Encoding::UTF_16LE).b.freeze
  TEST_BYTES = "\xFE\0a".b.freeze

  def setup
    super
    @backend = HostedLibraryFixtures::MemoryCredentials.new
    Store.backend = @backend
  end

  def code
    yield
    flunk "expected a refusal"
  rescue PhComposer::Library::Error => error
    error.code
  end

  def test_write_replace_read_and_delete_one_item_per_provider_and_connection
    assert_nil Store.read("test.hosted", "connection-1")
    Store.write("test.hosted", "connection-1", "synthetic-1")
    Store.write("test.hosted", "connection-2", "synthetic-2")
    Store.write("test.hosted", "connection-1", "synthetic-1b")
    assert_equal %w[synthetic-1b synthetic-2],
                 [Store.read("test.hosted", "connection-1"), Store.read("test.hosted", "connection-2")]
    assert_equal Encoding::BINARY, @backend.items.fetch(%w[test.hosted connection-1]).encoding
    assert Store.delete("test.hosted", "connection-1")
    refute Store.delete("test.hosted", "connection-1")
    assert_nil Store.read("test.hosted", "connection-1")
  end

  def test_keys_must_be_public_ids_and_values_bounded_text
    ["Synthetic Firm", "a@example.invalid", "", nil, "x" * 129].each do |bad|
      assert_equal "library.credential_store_failed", code { Store.write("test.hosted", bad, "value") }, bad.inspect
      assert_equal "library.credential_store_failed", code { Store.read(bad, "connection-1") }, bad.inspect
    end
    assert_equal "library.credential_store_failed", code { Store.write("test.hosted", "c", "") }
    assert_equal "library.credential_store_failed",
                 code { Store.write("test.hosted", "c", "x" * (Store::MAX_BYTES + 1)) }
    Store.write("test.hosted", "c", "x" * Store::MAX_BYTES)
    assert_empty(@backend.items.keys.reject { |key| key == %w[test.hosted c] })
  end

  # A failing backend's own text never reaches the caller; a platform without a store says so.
  def test_backend_failures_keep_only_a_code
    failing = Object.new
    failing.define_singleton_method(:write) { |*_arguments| raise IOError, "keychain item synthetic-secret locked" }
    Store.backend = failing
    error = assert_raises(PhComposer::Library::Error) { Store.write("test.hosted", "c", "synthetic-secret") }
    assert_equal "library.credential_store_failed", error.code
    refute_includes error.message, "synthetic-secret"
    assert_nil error.cause
    Store.backend = Store::Unavailable.new
    assert_equal "library.credential_store_unavailable", code { Store.read("test.hosted", "c") }
  end

  def test_windows_write_and_delete_pass_a_terminated_target_and_write_preserves_binary_bytes
    api = Module.new
    layout = Struct.new(:Flags, :Type, :TargetName, :Comment, :LastWrittenLow, :LastWrittenHigh, :CredentialBlobSize,
                        :CredentialBlob, :Persist, :AttributeCount, :Attributes, :TargetAlias, :UserName)
    layout.define_singleton_method(:malloc) { |_free| new }
    api.const_set(:CREDENTIALW, layout)
    calls = Minitest::Mock.new
    calls.expect(:write, 1) do |credential, flags|
      target = Fiddle::Pointer.new(credential.TargetName)
      blob = Fiddle::Pointer.new(credential.CredentialBlob)
      flags.zero? && target[0, WINDOWS_TARGET.bytesize] == WINDOWS_TARGET &&
        blob[0, credential.CredentialBlobSize] == TEST_BYTES
    end
    calls.expect(:delete, 1) do |target, type, flags|
      target[0, WINDOWS_TARGET.bytesize] == WINDOWS_TARGET &&
        type == Store::CredentialManager::CRED_TYPE_GENERIC && flags.zero?
    end
    api.define_singleton_method(:CredWriteW) { |*args| calls.write(*args) }
    api.define_singleton_method(:CredDeleteW) { |*args| calls.delete(*args) }

    with_native_api(Store::CredentialManager, api) do
      Store.write(PROVIDER, CONNECTION, TEST_BYTES)
      assert Store.delete(PROVIDER, CONNECTION)
    end
    calls.verify
  end

  def test_windows_read_frees_its_native_result_even_if_decoding_raises
    [false, true].each do |fail_decode|
      output = Fiddle::Pointer.malloc(1, Fiddle::RUBY_FREE)
      blob = Fiddle::Pointer[TEST_BYTES.dup]
      layout = Struct.new(:CredentialBlob, :CredentialBlobSize)
      credential = layout.new(blob, TEST_BYTES.bytesize)
      api = Module.new
      api.const_set(:CREDENTIALW, layout)
      layout.define_singleton_method(:new) do |address|
        raise IOError, "injected decode failure" if fail_decode

        credential if address.to_i == output.to_i
      end
      released = []
      api.define_singleton_method(:CredReadW) do |target, _type, _flags, slot|
        raise IOError, "unexpected target" unless target[0, WINDOWS_TARGET.bytesize] == WINDOWS_TARGET

        slot[0, Fiddle::SIZEOF_VOIDP] = [output.to_i].pack("J")
        1
      end
      api.define_singleton_method(:CredFree) do |buffer|
        released << buffer.to_i
        blob[0, TEST_BYTES.bytesize] = "\0" * TEST_BYTES.bytesize
      end

      with_native_api(Store::CredentialManager, api) { assert_native_read(fail_decode) }
      assert_equal [output.to_i], released
    end
  end

  def test_keychain_read_requests_only_password_data_and_frees_it_even_if_decoding_raises
    [false, true].each do |fail_decode|
      password = Fiddle::Pointer[TEST_BYTES.dup]
      api = Minitest::Mock.new
      api.expect(:SecKeychainFindGenericPassword, 0) do |_keychain, _service_size, _service, _account_size, _account,
                                                        length, content, item|
        length[0, 4] = [TEST_BYTES.bytesize].pack("L")
        content[0, Fiddle::SIZEOF_VOIDP] = [password.to_i].pack("J")
        length.define_singleton_method(:[]) { |*_args| raise IOError, "injected decode failure" } if fail_decode
        item.nil?
      end
      api.expect(:SecKeychainItemFreeContent, 0) do |attributes, buffer|
        password[0, TEST_BYTES.bytesize] = "\0" * TEST_BYTES.bytesize
        attributes.nil? && buffer.to_i == password.to_i
      end

      with_native_api(Store::Keychain, api) { assert_native_read(fail_decode) }
      api.verify
    end
  end

  # Loading the store never loads Fiddle or an OS library, so a platform without them still loads
  # Composer; only a backend's first use does.
  def test_loading_the_store_loads_no_fiddle_and_each_platform_gets_its_backend
    file = File.expand_path("../../src/ph_composer/library/connection/credential_store.rb", __dir__)
    script = 'module PhComposer; class CodedError < StandardError; end; module Library; ' \
             'class Error < CodedError; end; module Connection; PUBLIC_ID = /x/.freeze; end; end; end; load ARGV[0]; ' \
             'PhComposer::Library::Connection::CredentialStore::Keychain.new; ' \
             'print $LOADED_FEATURES.grep(/fiddle/).empty?'
    assert_equal "true", IO.popen([RbConfig.ruby, "-e", script, file], &:read)
    Store.backend = nil
    expected = if RUBY_PLATFORM.include?("darwin") then Store::Keychain
               elsif Gem.win_platform? then Store::CredentialManager
               else Store::Unavailable
               end
    assert_instance_of expected, Store.backend
  end

  private

  def with_native_api(platform, api, &block)
    Store.backend = platform.new
    Store.backend.stub(:api, api, &block)
  end

  def assert_native_read(fail_decode)
    if fail_decode
      assert_equal "library.credential_store_failed", code { Store.read(PROVIDER, CONNECTION) }
    else
      result = Store.read(PROVIDER, CONNECTION)
      assert_equal TEST_BYTES, result
      assert_equal Encoding::BINARY, result.encoding
    end
  end
end
