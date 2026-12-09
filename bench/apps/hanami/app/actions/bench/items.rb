# frozen_string_literal: true

module HanamiBench
  module Actions
    module Bench
      # GET /json/:seed
      class Items < HanamiBench::Action
        def handle(request, response)
          response.format = :json
          response.body = JSON.generate(ReferenceApp.items(Integer(request.params[:seed])))
        end
      end
    end
  end
end
