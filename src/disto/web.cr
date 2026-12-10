require "http/server"
require "json"
require "./auto"

module Disto
  # Minimal local web UI for a running `Disto::Auto`.
  #
  #   GET  /         dashboard (EventSource + Measure button)
  #   GET  /events   SSE stream of states, measurements and errors
  #   POST /trigger  host-side `raiseEvent 10`
  class Web
    INDEX = <<-HTML
      <!doctype html>
      <html>
      <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>DISTO</title>
        <style>
          body { font-family: system-ui, sans-serif; margin: 2rem; background:#111; color:#eee; }
          h1 { margin: 0 0 .25rem; }
          #state { color:#9cf; margin-bottom:1rem; }
          button { font-size:1.1rem; padding:.6rem 1.2rem; border-radius:.4rem;
                   border:0; background:#2d7; color:#012; font-weight:600; cursor:pointer; }
          ul { list-style:none; padding:0; }
          li { padding:.55rem .75rem; margin:.4rem 0; background:#1c1f24; border-radius:.4rem;
               font-variant-numeric: tabular-nums; }
          .m { font-size:1.4rem; }
          .s { color:#8ab; font-size:.9rem; }
        </style>
      </head>
      <body>
        <h1>Leica DISTO</h1>
        <div id="state">connecting…</div>
        <p>
          <label>Unit
            <select id="unit">
              <option value="m">m</option><option value="mm">mm</option>
              <option value="cm">cm</option><option value="ft">ft</option>
              <option value="in">in</option><option value="ft-in">ft-in</option>
            </select>
          </label>
          <label>Decimals
            <input id="precision" type="number" min="0" max="6" value="3" style="width:3.5rem">
          </label>
        </p>
        <button onclick="trigger()">Measure</button>
        <ul id="list"></ul>
        <script>
          const state = document.getElementById('state');
          const list = document.getElementById('list');
          const unit = document.getElementById('unit');
          const precision = document.getElementById('precision');
          unit.value = localStorage.getItem('disto.unit') || 'm';
          precision.value = localStorage.getItem('disto.precision') || '3';
          const save = () => {
            localStorage.setItem('disto.unit', unit.value);
            localStorage.setItem('disto.precision', precision.value);
          };
          unit.onchange = save;
          precision.onchange = save;

          function fmt(m) {
            const p = Math.max(0, Math.min(6, Number(precision.value) || 0));
            const v = m.distance;
            switch (unit.value) {
              case 'mm': return (v * 1000).toFixed(p) + ' mm';
              case 'cm': return (v * 100).toFixed(p) + ' cm';
              case 'ft': return (v / 0.3048).toFixed(p) + ' ft';
              case 'in': return (v / 0.0254).toFixed(p) + ' in';
              case 'ft-in': {
                const total = v / 0.0254;
                const ft = Math.floor(total / 12);
                const inch = total - ft * 12;
                return ft + "' " + inch.toFixed(p) + '"';
              }
              default: return v.toFixed(p) + ' m';
            }
          }

          const es = new EventSource('/events');
          es.addEventListener('state', e => state.textContent = e.data);
          es.addEventListener('measurement', e => {
            const m = JSON.parse(e.data);
            const li = document.createElement('li');
            li.innerHTML = '<div class="m">' + fmt(m) + '</div>' +
                           '<div class="s">tilt ' + m.inclination_deg.toFixed(2) + '° · #' + m.counter + '</div>';
            list.prepend(li);
          });
          es.addEventListener('error', e => { if (e.data) state.textContent = 'error: ' + e.data; });
          async function trigger() {
            await fetch('/trigger', { method: 'POST' });
          }
        </script>
      </body>
      </html>
      HTML

    def initialize(@auto : Auto, @port : Int32 = 8080)
    end

    def start : Nil
      server = HTTP::Server.new do |context|
        request = context.request
        case request.method
        when "GET"
          case request.path
          when "/"       then index(context)
          when "/events" then events(context)
          else                not_found(context)
          end
        when "POST"
          if request.path == "/trigger"
            @auto.trigger
            context.response.content_type = "text/plain"
            context.response.print "ok"
          else
            not_found(context)
          end
        else
          not_found(context)
        end
      end

      server.bind_tcp("0.0.0.0", @port)
      puts "DISTO UI: http://localhost:#{@port}"
      server.listen
    end

    private def index(context) : Nil
      context.response.content_type = "text/html; charset=utf-8"
      context.response.print INDEX
    end

    private def not_found(context) : Nil
      context.response.status = HTTP::Status::NOT_FOUND
      context.response.print "not found"
    end

    # Server-Sent Events. Each client connection is its own fiber; `select`
    # multiplexes the engine's channels exactly like a Go select loop.
    private def events(context) : Nil
      response = context.response
      response.headers["Content-Type"] = "text/event-stream"
      response.headers["Cache-Control"] = "no-cache"
      response.headers["Connection"] = "keep-alive"
      response << "retry: 1000\n\n"
      response.flush

      loop do
        select
        when state = @auto.states.receive
          response << "event: state\ndata: #{state}\n\n"
        when measurement = @auto.measurements.receive
          response << "event: measurement\ndata: #{measurement_json(measurement)}\n\n"
        when error = @auto.errors.receive
          response << "event: error\ndata: #{error.to_json}\n\n"
        end
        response.flush
      end
    rescue IO::Error
      # browser disconnected
    end

    private def measurement_json(m : Protocol::BasicMeasurement) : String
      %({"counter":#{m.counter},"distance":#{m.distance},"inclination_deg":#{m.inclination_deg},"direction":#{m.direction}})
    end
  end
end
