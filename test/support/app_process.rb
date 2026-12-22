# frozen_string_literal: true

require "net/http"
require "socket"
require "tempfile"
require_relative "wait_until"

# The app, started with the command of the production image on a free port.
class AppProcess
	include WaitUntil

	ROOT = File.expand_path("../..", __dir__)

	def self.boot(ziti_identity_base64:)
		app = new(ziti_identity_base64)
		app.wait_until("the app serving on #{app.url}") { app.up? }
		yield app
	ensure
		app&.stop
	end

	attr_reader :url

	def initialize(ziti_identity_base64)
		port = TCPServer.open("127.0.0.1", 0) { it.addr[1] }
		@url = "http://127.0.0.1:#{port}"
		@log = Tempfile.new("mufidjam")
		@pid = Process.spawn(
			{"PORT" => port.to_s, "ZITI_IDENTITY_BASE64" => ziti_identity_base64},
			"bundle", "exec", "falcon", "host", chdir: ROOT, %i[out err] => @log.path
		)
	end

	def up?
		address = URI(url)
		Net::HTTP.start(address.host, address.port, open_timeout: 2, read_timeout: 2) { it.get("/up").code == "200" }
	rescue SystemCallError, Net::OpenTimeout, Net::ReadTimeout
		false
	end

	def log = File.read(@log.path)

	def wait_for_log(text, timeout: 15) = wait_until("#{text.inspect} in the log", timeout:) { log.include?(text) }

	def stop
		Process.kill("INT", @pid)
		Process.wait(@pid)
	end
end
