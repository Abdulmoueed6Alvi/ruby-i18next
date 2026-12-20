# frozen_string_literal: true

module I18next
  # on / off / emit, like i18next's EventEmitter.
  module EventEmitter
    def on(events, callable = nil, &block)
      listener = callable || block
      events.to_s.split(" ").each { |event| observers[event] << listener }
      self
    end

    def off(event, callable = nil)
      if callable
        observers[event.to_s].delete(callable)
      else
        observers.delete(event.to_s)
      end
      self
    end

    def once(event, callable = nil, &block)
      listener = callable || block
      wrapper = nil
      wrapper = lambda do |*args|
        off(event, wrapper)
        listener.call(*args)
      end
      on(event, wrapper)
    end

    def emit(event, *args)
      observers.fetch(event.to_s, []).dup.each { |listener| listener.call(*args) }
      observers.fetch("*", []).dup.each { |listener| listener.call(event.to_s, *args) }
      nil
    end

    private

    def observers
      @observers ||= Hash.new { |h, k| h[k] = [] }
    end
  end
end
