# frozen_string_literal: true

# Ruby 3.x returns a Ractor::Port that answers #take; Ruby 4 renames it #value.
# Never call either directly in a spec: this works on every CI Ruby leg.
def ractor_result(port)
  port.respond_to?(:value) ? port.value : port.take
end
