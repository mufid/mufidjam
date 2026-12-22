# frozen_string_literal: true

require "falcon/service/server"
require "io/endpoint/wrapper"
require "tempfile"
require "ziti"

# Lets a running Falcon server also accept connections from an OpenZiti service.
# A Ziti failure is logged and retried, and never reaches the TCP listener.
class ZitiListener
	SERVICE = "mufidjam"
	RETRY_INTERVAL = 60

	class Service < Falcon::Service::Server
		def run(...)
			super.tap { |server| ZitiListener.from_env&.run(server) }
		end
	end

	def self.from_env(env = ENV)
		encoded_identity = env["ZITI_IDENTITY_BASE64"].to_s
		new(encoded_identity) unless encoded_identity.empty?
	end

	def initialize(encoded_identity, retry_interval: RETRY_INTERVAL)
		@encoded_identity = encoded_identity
		@retry_interval = retry_interval
	end

	def run(server)
		Async do
			loop do
				accept_connections(server)
			rescue StandardError, LoadError => error
				Console.error(self, "Not reachable over Ziti. The TCP listener is not affected. Next try in #{@retry_interval}s.", error)
				sleep(@retry_interval)
			end
		end
	end

	private

	def accept_connections(server)
		socket = bind
		Console.info(self, "Listening on Ziti service #{SERVICE.inspect}.")
		IO::Endpoint::Wrapper.default.accept(socket, &server.method(:accept))
	ensure
		socket&.close
	end

	# libziti blocks for 30 seconds when the controller does not answer, so it must not run in the event loop.
	def bind
		identity = identity_path
		thread = Thread.new { Ziti::Server.bind(service: SERVICE, identity:) }
		thread.report_on_exception = false
		thread.value
	end

	# libziti logs the text of an identity that it cannot use, private key included, so it only gets a path.
	# The path stays the same, because the SDK keeps one Ziti context per identity.
	def identity_path
		identity = @encoded_identity.strip.unpack1("m0")
		@identity_file ||= Tempfile.new("ziti-identity").tap do |file|
			file.write(identity)
			file.close
		end
		@identity_file.path
	rescue ArgumentError
		raise Ziti::Error, "ZITI_IDENTITY_BASE64 is not base64"
	end
end
