# frozen_string_literal: true

module Bench
  class Report
    SCENARIOS = {
      "hello" => "GET /hello answers a constant plain text body.",
      "json" => "GET /json/:seed builds 20 records from the seed and serializes them.",
      "slow_upstream" => "GET /slow/:id makes one HTTP request to an upstream that answers after 200 ms " \
                         "and relays its JSON.",
      "routes_10k" => "10,000 routes are declared, and requests are spread over all of them."
    }.freeze

    LIMITS = [
      "These figures describe the machine above and nothing else. Another CPU, kernel or load gives other numbers.",
      "The load is closed-loop: a slow answer delays the next request, so stalls hide the requests that would " \
      "have been sent during them (coordinated omission). Latencies are those wrk measured, not corrected.",
      "wrk, the upstream and the application share the machine. Pinning them to separate CPUs lowers the " \
      "interference but does not remove it.",
      "Status codes are counted under load; the bodies are verified once, before it, by bin/check.",
      "slow_upstream depends on the thread count: a threaded server holds as many waiting requests as it " \
      "has threads, a fiber server holds as many as there are connections. That is what the scenario shows, " \
      "and the thread setting used is stated in the setup.",
      "Memory is the resident size of the application and its child processes right after the measurement. " \
      "It is not a measure of what the application needs.",
      "A few runs give a median and a range. They do not give a confidence interval."
    ].freeze

    # Added when the document measured Fuchikoma.
    FUCHIKOMA_LIMIT = "Fuchikoma is the framework this harness belongs to. It has no router yet: its hello " \
                      "application compares the path itself, which is less work than the other frameworks do, " \
                      "so its figure does not compare a framework with a framework."

    COLUMNS = '<thead><tr><th>Application</th><th class="n">Requests/s</th><th></th>' \
              '<th class="n">Range over runs</th><th class="n">p99 latency</th><th class="n">Memory</th>' \
              '<th class="n">Runs</th></tr></thead>'
  end
end
