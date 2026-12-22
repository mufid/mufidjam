# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "socket"
require "tmpdir"
require_relative "wait_until"

# A throwaway Ziti network on loopback ports with the objects that production needs.
# Its home is a temp dir, because the `ziti` CLI would otherwise use the login of a real controller.
class ZitiNetwork
	include WaitUntil

	def self.available? = ENV["PATH"].split(File::PATH_SEPARATOR).any? { File.executable?(File.join(it, "ziti")) }

	def self.start
		network = new
		network.start
		yield network
	ensure
		network&.stop
	end

	def initialize
		@dir = Dir.mktmpdir("ziti-network")
		@env = {"HOME" => @dir, "XDG_CONFIG_HOME" => @dir, "ZITI_CONFIG_DIR" => @dir}
		@pids = []
	end

	def start
		controller_port, router_port = free_ports(2)
		run_in_background("edge", "quickstart", "--home", File.join(@dir, "quickstart"),
			"--ctrl-address", "127.0.0.1", "--ctrl-port", controller_port,
			"--router-address", "127.0.0.1", "--router-port", router_port)
		wait_until("the edge router online", timeout: 60) { router_online?(controller_port) }
		create_objects
	end

	def host_identity_base64 = [File.read(identity_path("mufidjam-host"))].pack("m0")

	def allow_hosting
		cli("edge", "create", "service-policy", "mufidjam-bind", "Bind", "--service-roles", "@mufidjam", "--identity-roles", "@mufidjam-host")
	end

	def wait_until_hosted = wait_until("a host of the service") { list("terminators").any? }

	def forbid_hosting
		cli("edge", "delete", "service-policy", "mufidjam-bind")
		wait_until("the service losing its host") { list("terminators").empty? }
	end

	# The URL of a local port that a Ziti client forwards to the service.
	def dial_service
		wait_until_hosted
		port = free_ports(1).first
		run_in_background("tunnel", "proxy", "--cli-agent=false", "--identity", identity_path("laptop"), "mufidjam:#{port}")
		wait_until("the Ziti client listening") { listening?(port) }
		"http://127.0.0.1:#{port}"
	end

	def stop
		@pids.each { Process.kill("TERM", -it) }
		@pids.each { Process.wait(it) }
	ensure
		FileUtils.remove_entry(@dir)
	end

	private

	def create_objects
		cli("edge", "create", "service", "mufidjam")
		create_identity("mufidjam-host")
		create_identity("laptop", "--role-attributes", "devices")
		allow_hosting
		cli("edge", "create", "service-policy", "mufidjam-dial", "Dial", "--service-roles", "@mufidjam", "--identity-roles", "#devices")
		cli("edge", "create", "edge-router-policy", "all-routers", "--identity-roles", "#all", "--edge-router-roles", "#all")
		cli("edge", "create", "service-edge-router-policy", "all-routers", "--service-roles", "#all", "--edge-router-roles", "#all")
	end

	def create_identity(name, *options)
		token = File.join(@dir, "#{name}.jwt")
		cli("edge", "create", "identity", name, *options, "--jwt-output-file", token)
		cli("edge", "enroll", token, "--out", identity_path(name))
	end

	def identity_path(name) = File.join(@dir, "#{name}.json")

	def router_online?(controller_port)
		cli("edge", "login", "127.0.0.1:#{controller_port}", "--username", "admin", "--password", "admin", "--yes")
		list("edge-routers").any? { it["isOnline"] }
	rescue RuntimeError
		false
	end

	# The CLI can print a notice before the JSON.
	def list(objects) = JSON.parse(cli("edge", "list", objects, "--output-json")[/^\{.*\}/m]).fetch("data")

	def cli(*arguments)
		output, status = Open3.capture2e(@env, "ziti", *arguments)
		status.success? ? output : raise("ziti #{arguments.join(" ")} failed: #{output}")
	end

	def run_in_background(*arguments)
		log = File.join(@dir, "#{arguments[1]}.log")
		@pids << Process.spawn(@env, "ziti", *arguments.map(&:to_s), %i[out err] => log, pgroup: true)
	end

	def listening?(port)
		TCPSocket.new("127.0.0.1", port).close
		true
	rescue SystemCallError
		false
	end

	def free_ports(count)
		servers = Array.new(count) { TCPServer.new("127.0.0.1", 0) }
		servers.map { it.addr[1] }
	ensure
		servers.each(&:close)
	end
end
