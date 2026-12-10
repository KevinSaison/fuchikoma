# frozen_string_literal: true

require "cgi/escape"

module Bench
  class Report
    # Escaping and number formatting for the parts of the page.
    module Html
      private

      def h(value) = CGI.escapeHTML(value.to_s)

      def number(value, digits = 0)
        whole, fraction = format("%.#{digits}f", value).split(".")
        [whole.reverse.scan(/\d{1,3}/).join(",").reverse, fraction].compact.join(".")
      end

      def short(commit) = h(commit.to_s[0, 7])

      def section(title, body) = "<section>\n<h2>#{h(title)}</h2>\n#{body}\n</section>"
    end
  end
end
