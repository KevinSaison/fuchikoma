# frozen_string_literal: true

module Bench
  # The only stylesheet of the report page, inline, with a dark variant.
  class Report
    STYLE = <<~CSS
      :root { color-scheme: light dark; --bg: #fbfbf9; --fg: #1d1d1b; --muted: #61615c; --line: #d9d9d2;
              --bar: #3b6ea5; --warn: #9a4a00; --code: #eeeee8; }
      @media (prefers-color-scheme: dark) {
        :root { --bg: #161615; --fg: #e8e8e3; --muted: #a1a19a; --line: #34342f; --bar: #6f9fd3; --warn: #e0a35c;
                --code: #242421; }
      }
      body { margin: 0; background: var(--bg); color: var(--fg); font: 16px/1.5 system-ui, sans-serif; }
      main { max-width: 56rem; margin: 0 auto; padding: 1.5rem 1rem 4rem; }
      h1 { font-size: 1.8rem; margin: 0 0 .5rem; }
      h2 { font-size: 1.3rem; margin: 2.5rem 0 .5rem; border-bottom: 1px solid var(--line); padding-bottom: .25rem; }
      h3 { font-size: 1.05rem; margin: 1.5rem 0 .5rem; }
      .lead, section > p { color: var(--muted); }
      code { background: var(--code); padding: .1em .35em; border-radius: 3px; font-size: .9em; }
      .scroll { overflow-x: auto; }
      table { border-collapse: collapse; width: 100%; font-variant-numeric: tabular-nums; }
      th, td { text-align: left; padding: .4rem .6rem; border-bottom: 1px solid var(--line); vertical-align: top; }
      thead th { font-size: .85rem; color: var(--muted); font-weight: 600; white-space: nowrap; }
      .n { text-align: right; white-space: nowrap; }
      td.bar { width: 30%; min-width: 6rem; }
      td.bar span { display: block; height: .8rem; margin-top: .3rem; background: var(--bar); border-radius: 2px; }
      .warn { color: var(--warn); font-size: .9rem; }
      dl { display: grid; grid-template-columns: max-content 1fr; gap: .25rem 1rem; margin: 0; }
      dt { color: var(--muted); }
      dd { margin: 0; overflow-wrap: anywhere; }
      li { margin: .35rem 0; }
      details { color: var(--muted); font-size: .9rem; overflow-wrap: anywhere; }
    CSS
  end
end
