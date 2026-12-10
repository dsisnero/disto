require "./disto"
require "./disto/cli"

STDOUT.sync = true
STDERR.sync = true

begin
  Disto::CLI.run(ARGV)
rescue e : Exception
  STDERR.puts "error: #{e.message}"
  exit 1
end
