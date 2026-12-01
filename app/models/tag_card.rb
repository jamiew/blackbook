# A tag's strokes drawn white on black at link-preview size, for tags with no
# final image of their own. Oriented the way the player orients it.
class TagCard
  WIDTH = 1200
  HEIGHT = 630
  PADDING = 56
  # Each stroke goes to ImageMagick as one -draw argument, and Linux caps a
  # single argument at 128KB. 4,000 points stays far below that.
  MAX_POINTS = 4_000
  # Bump to redraw every cached card.
  VERSION = 1

  def initialize(tag)
    @tag = tag
  end

  def drawable?
    @tag.gml.present? && strokes.any?
  end

  def cache_key
    [@tag.cache_key_with_version, 'card', VERSION]
  end

  def png
    Tempfile.create(['tag-card', '.png']) do |file|
      MiniMagick.convert do |convert|
        convert.size "#{WIDTH}x#{HEIGHT}"
        convert << 'xc:black'
        convert.fill 'none'
        convert.stroke 'white'
        convert.strokewidth 7
        convert.draw 'stroke-linecap round stroke-linejoin round'
        polylines.each { |line| convert.draw line }
        convert << "png:#{file.path}"
      end
      File.binread(file.path)
    end
  end

  private

  # Points as [x, y], quarter-turned for sideways captures and thinned so the
  # whole tag fits under MAX_POINTS.
  def strokes
    @strokes ||= begin
      raw = oriented(@tag.player_data)
      step = [(raw.sum(&:size).to_f / MAX_POINTS).ceil, 1].max
      raw.map { |points| thin(points, step) }
    end
  end

  def oriented(data)
    raw = data[:strokes].map { |stroke| stroke[:points].map { |point| point.first(2) } }
    return raw unless landscape?(data[:up], raw)

    raw.map { |points| points.map { |px, py| [py, 1 - px] } }
  end

  # Same rule as canvasplayer's isLandscape: trust <up> when it points
  # somewhere, otherwise only a sideways capture has y beyond 1.
  def landscape?(vector, raw)
    ux = vector&.dig(:x).to_f
    uy = vector&.dig(:y).to_f
    return ux.abs > uy.abs if ux.nonzero? || uy.nonzero?

    raw.any? { |points| points.any? { |point| point[1] > 1 } }
  end

  def thin(points, step)
    kept = points.each_slice(step).map(&:first)
    kept << points.last unless kept.last.equal?(points.last)
    kept
  end

  def polylines
    place = fit
    strokes.map do |points|
      # A one-point stroke still needs two to draw; the round cap makes it a dot.
      points *= 2 if points.size == 1
      "polyline #{points.map { |point| place.call(point) }.join(' ')}"
    end
  end

  # Maps a capture point to canvas pixels, scaled to fit and centred.
  def fit
    (min_x, min_y), (span_x, span_y) = bounds
    scale = [(WIDTH - (2 * PADDING)) / span_x, (HEIGHT - (2 * PADDING)) / span_y].min
    left = (WIDTH - (span_x * scale)) / 2
    top = (HEIGHT - (span_y * scale)) / 2

    ->((px, py)) { format('%<x>.1f,%<y>.1f', x: left + ((px - min_x) * scale), y: top + ((py - min_y) * scale)) }
  end

  # The corner the tag starts from and how far it spans, never zero wide.
  def bounds
    all = strokes.flatten(1)
    min_x, max_x = all.map(&:first).minmax
    min_y, max_y = all.map(&:last).minmax
    [[min_x, min_y], [[max_x - min_x, 1e-6].max, [max_y - min_y, 1e-6].max]]
  end
end
