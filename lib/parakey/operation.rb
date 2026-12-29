module Parakey
  # #call wraps StandardError in Failure. #call! raises the failure but returns
  # the Success unchanged; use .value! to extract the value.
  module Operation
    def self.included(base)
      base.include Dry::Monads[:result]
      base.prepend(Call)
    end

    module Call
      def call(*, **, &)
        super
      rescue StandardError => e
        Failure(e)
      end
    end

    def call!(...)
      result = call(...)
      raise result.failure if result.failure?

      result
    end

    private

    def argument!(message)
      raise Parakey::ArgumentError, message
    end

    # Parakey returns a whole page. A skip between page boundaries selects the page containing that offset.
    # @rbs (::Integer skip, ::Integer take) -> ::Hash[::Symbol, untyped]
    def page_params(skip, take)
      argument! 'Take must be a positive number.' unless take.to_i.positive?

      {
        domainId: Parakey.config.domain_id,
        limit: take,
        page: skip.div(take) + 1
      }
    end
  end
end
