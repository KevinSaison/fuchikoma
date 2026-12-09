# frozen_string_literal: true

module HanamiBench
  module Actions
    module Bench
      # GET /slow/:id
      class Slow < HanamiBench::Action
        def handle(request, response)
          response.format = :json
          response.body = ReferenceApp.delayed(request.params[:id])
        end
      end
    end
  end
end
