module MotionHelper
  MOTION_BINS = 48

  # Use the original samples: player_data rounds timestamps and substitutes zero
  # for missing ones. This chart must not inherit playback's timing repairs.
  def motion_profile(tag)
    drawing = motion_drawing(tag.gml_hash)
    seconds, omitted, diagonal = motion_measurements(drawing)
    empty = { speeds: [], seconds: 0.0, peak: 0.0, omitted: omitted }
    return empty unless seconds.finite? && diagonal.finite?

    # A stationary capture has zero distance, even when its bounds are a point.
    diagonal = 1.0 if diagonal.zero?
    bin_seconds = seconds / MOTION_BINS
    return empty unless bin_seconds.positive?

    speeds = motion_speeds(drawing, seconds, diagonal, bin_seconds)
    return empty unless speeds.all?(&:finite?)

    { speeds: speeds, seconds: seconds, peak: speeds.max, omitted: omitted }
  end

  private

  def motion_drawing(gml)
    root = gml.is_a?(Hash) ? (gml['gml'] || gml['GML']) : nil
    root['tag']['drawing'] if root.is_a?(Hash) && root['tag'].is_a?(Hash)
  end

  def motion_measurements(drawing)
    bounds = [Float::INFINITY, Float::INFINITY, -Float::INFINITY, -Float::INFINITY]
    seconds = 0.0
    omitted = 0
    each_motion_interval(drawing) do |previous, point|
      update_motion_bounds(bounds, point)
      next unless previous

      duration = motion_interval_duration(previous, point)
      if duration
        seconds += duration
      else
        omitted += 1
      end
    end
    [seconds, omitted, Math.hypot(bounds[2] - bounds[0], bounds[3] - bounds[1])]
  end

  def update_motion_bounds(bounds, point)
    x, y, = point
    return unless x && y

    bounds[0] = x if x < bounds[0]
    bounds[1] = y if y < bounds[1]
    bounds[2] = x if x > bounds[2]
    bounds[3] = y if y > bounds[3]
  end

  def motion_speeds(drawing, seconds, diagonal, bin_seconds)
    distances = Array.new(MOTION_BINS, 0.0)
    elapsed = 0.0
    each_motion_interval(drawing) do |previous, point|
      duration = motion_interval_duration(previous, point)
      next unless duration

      distance = Math.hypot((point[0] - previous[0]) / diagonal, (point[1] - previous[1]) / diagonal)
      finish = [elapsed + duration, seconds].min
      add_motion_distance(distances, elapsed, finish, [distance, duration], bin_seconds)
      elapsed = finish
    end
    distances.map { |distance| distance / bin_seconds }
  end

  def add_motion_distance(distances, elapsed, finish, interval, bin_seconds)
    distance, duration = interval
    first_bin = [(elapsed / bin_seconds).floor, MOTION_BINS - 1].min
    last_bin = [(finish / bin_seconds).ceil - 1, MOTION_BINS - 1].min
    # Intervals occupy consecutive drawing time, so across the whole capture
    # this visits at most one bin per interval plus the 47 bin boundaries.
    (first_bin..last_bin).each do |index|
      overlap = [finish, (index + 1) * bin_seconds].min - [elapsed, index * bin_seconds].max
      distances[index] += distance * (overlap / duration) if overlap.positive?
    end
  end

  # Keep every point, including invalid samples, so they break adjacency rather
  # than inventing a segment across unreadable coordinates or missing timing.
  def each_motion_interval(drawing)
    Array.wrap(drawing).each do |layer|
      next unless layer.is_a?(Hash)

      Array.wrap(layer['stroke']).each do |stroke|
        next unless stroke.is_a?(Hash)

        previous = nil
        Array.wrap(stroke['pt']).each do |raw|
          point = if raw.is_a?(Hash)
                    [motion_number(raw['x']), motion_number(raw['y']), motion_number(raw['time'])]
                  else
                    [nil, nil, nil]
                  end
          yield previous, point
          previous = point
        end
      end
    end
  end

  def motion_number(value)
    number = Float(value, exception: false)
    number if number&.finite?
  end

  def motion_interval_duration(previous, point)
    return unless previous&.all? && point.all?
    return unless motion_times_valid?(previous[2], point[2])

    duration = point[2] - previous[2]
    duration if duration.finite? && duration.positive?
  end

  def motion_times_valid?(previous_time, time)
    !previous_time.negative? && !time.negative?
  end
end
