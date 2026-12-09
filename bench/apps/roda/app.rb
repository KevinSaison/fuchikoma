# frozen_string_literal: true

require "bundler/setup"
require "roda"
require_relative "../shared"

# The four scenarios in Roda's routing tree.
class App < Roda
  plugin :json
  plugin :plain_hash_response_headers
  plugin :hash_branches

  # Declares one branch for each prefix of each level, as r10k does for Roda.
  def self.declare(namespace, level)
    Bench::Routes::PREFIXES.each do |prefix|
      next declare_leaf(namespace, prefix) if level == Bench::Routes::LEVELS

      child = "#{namespace}/#{prefix}"
      hash_branch(namespace, prefix) do |r|
        r.on(String) { |value| (@values ||= []) << value and r.hash_branches(child) }
      end
      declare(child, level + 1)
    end
  end

  def self.declare_leaf(namespace, prefix)
    hash_branch(namespace, prefix) do |r|
      r.get(String) do |value|
        response["content-type"] = "text/plain"
        ReferenceApp.route_body(r.path_info, *@values, value)
      end
    end
  end

  declare("", 1) if ReferenceApp.routes_scenario?

  route do |r|
    r.get "hello" do
      response["content-type"] = "text/plain"
      "Hello, World!"
    end

    r.get("json", Integer) { |seed| ReferenceApp.items(seed) }

    r.get "slow", String do |id|
      response["content-type"] = "application/json"
      ReferenceApp.delayed(id)
    end

    r.hash_branches("")
  end
end
