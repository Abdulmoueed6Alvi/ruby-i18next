# frozen_string_literal: true

module I18next
  # Writes i18next's log and warning lines when debug is on. Pass logger: with any
  # object that answers #info, #warn and #error (a Ruby Logger works).
  class Logger
    attr_accessor :debug, :prefix

    def initialize(output = nil, debug: false, prefix: "i18next:")
      @output = output
      @debug = debug
      @prefix = prefix
      @seen = {}
    end

    def log(*args) = forward(:info, args, debug_only: true)

    def warn(*args) = forward(:warn, args, debug_only: true)

    def error(*args) = forward(:error, args, debug_only: false)

    def once(key, level, *args)
      return nil if !@debug || @seen.key?(key) || @seen.size >= 1000

      @seen[key] = true
      public_send(level, *args)
    end

    def create(name) = self.class.new(@output, debug: @debug, prefix: "#{@prefix}:#{name}:")

    private

    def forward(level, args, debug_only:)
      return nil if debug_only && !@debug

      message = args.map { |a| a.is_a?(String) ? a.gsub(/[\x00-\x1F\x7F]/, " ") : a.inspect }.join(" ")
      message = "#{@prefix} #{message}"
      if @output
        @output.public_send(level, message)
      else
        Kernel.warn(message)
      end
      nil
    end
  end
end
