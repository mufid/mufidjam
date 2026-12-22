# frozen_string_literal: true

require_relative "test_helper"
require_relative "support/ziti_network"
require "async/http/endpoint"
require "async/websocket/client"
require "console/capture"
require_relative "../lib/ziti_listener"

class ZitiNetworkTest < Minitest::Test
	parallelize_me!

	def test_ziti_and_tcp_visitors_are_served_and_share_a_room
		skip "needs the ziti CLI on PATH" unless ZitiNetwork.available?

		ZitiNetwork.start do |network|
			AppProcess.boot("ZITI_IDENTITY_BASE64" => network.host_identity_base64) do |app|
				over_ziti = network.dial_service

				[app.url, over_ziti].each do |url|
					response = Net::HTTP.get_response(URI(url))
					assert_equal "302", response.code
					assert_match %r{\A/room/\h+\z}, response["location"]
				end
				assert_equal "from Ziti", relay("from Ziti", sender: over_ziti, receiver: app.url)
				assert_equal "from TCP", relay("from TCP", sender: app.url, receiver: over_ziti)
			end
		end
	end

	def test_the_service_is_hosted_again_after_its_bind_policy_was_removed_and_restored
		skip "needs the ziti CLI on PATH" unless ZitiNetwork.available?

		ZitiNetwork.start do |network|
			Sync do
				Console.logger = Console::Logger.new(log = Console::Capture.new)
				listener = ZitiListener.new(network.host_identity_base64, retry_interval: 1).run(falcon_server)
				network.wait_until_hosted
				network.forbid_hosting
				network.wait_until("the listener noticing it") { log.include?(/Not reachable over Ziti/) }
				network.allow_hosting

				assert_equal "hello", Net::HTTP.get(URI(network.dial_service))
			ensure
				listener&.stop
			end
		end
	end

	private

	def falcon_server
		app = Falcon::Server.middleware(->(_env) { [200, {}, ["hello"]] })
		Falcon::Server.new(app, nil, protocol: Async::HTTP::Protocol::HTTP1, scheme: "http")
	end

	# Sends the text as the user ID of a presence message, and returns the one that the receiver gets.
	def relay(text, sender:, receiver:)
		Sync do |task|
			join_room(receiver) do |incoming|
				received = task.async { task.with_timeout(5) { JSON.parse(incoming.read.to_str)["userId"] } }
				join_room(sender) do |outgoing|
					Protocol::WebSocket::TextMessage.generate({type: "presence", userId: text, presence: {}}).send(outgoing)
					outgoing.flush
					received.wait
				end
			end
		end
	end

	def join_room(url, &)
		Async::WebSocket::Client.connect(Async::HTTP::Endpoint.parse("#{url}/ws/shared-room"), &)
	end
end
