# frozen_string_literal: true

module WaitUntil
	def wait_until(expectation, timeout: 15)
		deadline = Time.now + timeout
		until yield
			raise "#{expectation} did not happen within #{timeout}s" if Time.now > deadline
			sleep 0.1
		end
	end
end
