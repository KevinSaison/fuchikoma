# frozen_string_literal: true

Rage.routes.draw do
  get "/hello", to: "bench#hello"
  get "/json/:seed", to: "bench#items"
  get "/slow/:id", to: "bench#slow"

  Bench::Routes.new.patterns.each { |pattern| get pattern, to: "bench#route" } if ReferenceApp.routes_scenario?
end
