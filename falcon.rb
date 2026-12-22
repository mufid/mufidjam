#!/usr/bin/env -S falcon host
# frozen_string_literal: true

require "falcon/environment/server"
require "falcon/environment/rackup"
require_relative "lib/ziti_listener"

service "mufidjam" do
	include Falcon::Environment::Server
	include Falcon::Environment::Rackup

	service_class ZitiListener::Service
	url { "http://0.0.0.0:#{ENV.fetch("PORT", 9292)}" }

	# Rooms live in the memory of one process, so a second worker would split them.
	count 1
end
