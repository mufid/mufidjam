# frozen_string_literal: true

require_relative "test_helper"
require "json"
require "openssl"

class ZitiIdentityTest < Minitest::Test
	parallelize_me!

	PRIVATE_KEY = OpenSSL::PKey::EC.generate("prime256v1")
	LIBZITI_LOAD_TIMEOUT = 30

	def test_without_an_identity_only_tcp_is_served
		[nil, ""].each do |unset|
			AppProcess.boot(ziti_identity_base64: unset) do |app|
				assert_predicate app, :up?
				refute_match(/over Ziti|Ziti service/, app.log)
			end
		end
	end

	def test_a_damaged_identity_is_reported_without_its_content_and_tcp_is_served
		json = identity("https://127.0.0.1:1")
		key_content = PRIVATE_KEY.to_pem.lines[1][0, 12]
		with_raw_line_breaks = [json.gsub('\n', "\n")].pack("m0")
		truncated = [json[..-20]].pack("m0")

		[with_raw_line_breaks, truncated, json].each do |damaged|
			AppProcess.boot(ziti_identity_base64: damaged) do |app|
				app.wait_for_log("ZITI_IDENTITY_BASE64 is not the base64 of an enrolled identity file")

				assert_predicate app, :up?
				refute_includes app.log, key_content
				refute_includes app.log, "PRIVATE KEY"
			end
		end
	end

	def test_an_unreachable_controller_is_reported_and_tcp_is_served_meanwhile
		closed_port = TCPServer.open("127.0.0.1", 0) { it.addr[1] }

		AppProcess.boot(ziti_identity_base64: [identity("https://127.0.0.1:#{closed_port}")].pack("m0")) do |app|
			assert_predicate app, :up?
			app.wait_for_log("Not reachable over Ziti", timeout: LIBZITI_LOAD_TIMEOUT + 10)

			assert_includes app.log, "operation did not complete in time"
			assert_predicate app, :up?
			refute_includes app.log, "PRIVATE KEY"
		end
	end

	private

	def identity(controller)
		certificate = self_signed_certificate.to_pem
		JSON.generate(ztAPI: "#{controller}/edge/client/v1", id: {key: "pem:#{PRIVATE_KEY.to_pem}", cert: "pem:#{certificate}", ca: "pem:#{certificate}"})
	end

	def self_signed_certificate
		OpenSSL::X509::Certificate.new.tap do |certificate|
			certificate.version = 2
			certificate.serial = 1
			certificate.subject = certificate.issuer = OpenSSL::X509::Name.parse("/CN=mufidjam-test")
			certificate.public_key = PRIVATE_KEY
			certificate.not_before = Time.now - 60
			certificate.not_after = Time.now + 3600
			certificate.sign(PRIVATE_KEY, "SHA256")
		end
	end
end
