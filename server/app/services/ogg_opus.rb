# Just enough of the Ogg Opus format to know that a file is one, and that it's all there.
module OggOpus
  RATE = 48_000 # Opus always counts at 48 kHz
  TAIL = 128 * 1024 # an Ogg page is at most 64 KB, so the last one starts within this

  # Its length in milliseconds, from the last page's position; nil if it isn't Ogg Opus.
  def self.duration_ms(path)
    File.open(path, "rb") do |file|
      head = file.read(64).to_s
      return unless head.start_with?("OggS") && head.include?("OpusHead")

      file.seek([ file.size - TAIL, 0 ].max)
      tail = file.read
      last = tail.rindex("OggS")
      position = last && tail[last + 6, 8]
      return unless position&.bytesize == 8
      samples = position.unpack1("q<")
      samples.positive? ? samples * 1000 / RATE : nil
    end
  end
end
