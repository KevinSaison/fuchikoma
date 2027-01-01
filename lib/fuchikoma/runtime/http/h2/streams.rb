# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # The streams of one connection that are not answered yet: what each one is
        # owed, and the task that pays it. The callbacks of the library only take
        # note; tasks are started and streams reset once it has returned.
        class Streams
          def initialize(connection, limits, answerer, goodbye)
            @connection = connection
            @limits = limits
            @answerer = answerer
            @goodbye = goodbye
            @resets = ResetBudget.new(limits, answerer)
            @exchanges = {}
            @last_id = @opened = 0
            @idle_since = now
          end

          # A stream the library has just seen. It tells again for the trailers.
          def open(stream)
            return if @exchanges.key?(stream.id) || stream.id <= @last_id

            @last_id = stream.id
            exchange = Exchange.new(stream, @limits).listen
            exchange.excess! if excess?(stream.id)
            @exchanges[stream.id] = exchange
          end

          # Does what follows from the frame the library has just taken for the stream
          # +id+, whose header block has ended.
          def advance(id)
            exchange = @exchanges[id]
            return unless exchange&.receiving?

            code = exchange.violation
            raise Refusal, code if code
            return turn_away(exchange, id) if exchange.excess?

            exchange.invite
            check_body_total(exchange)
            dispatch(exchange, id)
          end

          # Whether the stream +id+ has been used and is closed.
          def over?(id)
            id.odd? && id <= @last_id && @exchanges[id]&.stream&.closed? != false
          end

          def reset_by_client(id)
            exchange = @exchanges[id]
            return unless exchange

            task = exchange.task
            # A task that is only starting cannot be there to be cancelled.
            task.is_a?(Task) ? task.cancel : remove(id)
            @resets.spend
          end

          # Tells the client that nothing new is taken. Streams already started go on;
          # the connection ends with the last one.
          def go_away(code = NO_ERROR)
            return if @goodbye.said?

            @goodbye.say(code, @last_id)
            @goodbye.wind_up if @exchanges.empty? && code == NO_ERROR
          end

          # Since when there has been no stream, or nil while there is one.
          def idle_since
            @idle_since if @exchanges.empty? && !@goodbye.said?
          end

          # The first time a body still coming in has to be complete, or nil.
          def deadline
            @exchanges.filter_map { |_, one| one.deadline }.min
          end

          def refuse_late(time)
            late = @exchanges.select { |_, one| one.deadline&.<=(time) }
            late.each { |id, one| refuse(one, id, 408) }
          end

          # Cancels every task, and waits for each to end.
          def cancel
            tasks = @exchanges.filter_map { |_, one| one.task unless one.task == :starting }
            tasks.each(&:cancel)
            tasks.each(&:join)
          end

          private

          def dispatch(exchange, id)
            status = exchange.refusal
            return unless status || exchange.ready?

            return refuse(exchange, id, status) if status

            request = exchange.dispatch(@connection)
            run(exchange, id, "request") { @answerer.answer(exchange.stream, request) { go_away } }
          end

          # A stream opened after a GOAWAY, or above the number that may be open at
          # once. Every stream not answered yet counts, and so do tasks that were
          # cancelled and have not ended.
          def excess?(id)
            last = @goodbye.last_id
            (!last.nil? && id > last) || @exchanges.size >= @limits.max_concurrent_streams
          end

          def turn_away(exchange, id)
            exchange.turn_away
            remove(id)
            @resets.spend
          end

          def refuse(exchange, id, status)
            exchange.refused
            run(exchange, id, "refusal") { @answerer.refuse(exchange.stream, status) }
          end

          def run(exchange, id, name)
            # The last stream of the connection is followed by a GOAWAY.
            go_away if (@opened += 1) == @limits.max_requests
            # Set before the task starts: it may finish at once.
            exchange.task = :starting
            task = Runtime.current_task.spawn(name: name, supervised: true) do
              yield
            ensure
              remove(id)
            end
            exchange.task = task if @exchanges.key?(id)
          end

          # The bodies that all the streams hold together are limited too.
          def check_body_total(exchange)
            total = @exchanges.sum { |_, one| one.body.bytesize }
            exchange.reject(413) if total > @limits.max_connection_body
          end

          def remove(id)
            return unless @exchanges.delete(id) && @exchanges.empty?

            @idle_since = now
            @goodbye.wind_up if @goodbye.said?
          end

          def now
            Process.clock_gettime(Process::CLOCK_MONOTONIC)
          end
        end
      end
    end
  end
end
