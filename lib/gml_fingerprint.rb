require 'digest'
require 'rexml/document'

# Identifies the drawing independently of filenames, timestamps, and float formatting.
module GmlFingerprint
  module_function

  def call(gml)
    document = REXML::Document.new(gml)
    points = REXML::XPath.match(document, '//pt').filter_map { |point| point_key(point) }
    return if points.empty?

    Digest::SHA256.hexdigest(points.join(';'))
  rescue REXML::ParseException
    nil
  end

  def point_key(point)
    x = point.elements['x']&.text
    y = point.elements['y']&.text
    return if x.nil? || y.nil?

    format('%<x>.5f,%<y>.5f', x: Float(x), y: Float(y))
  rescue ArgumentError, TypeError
    nil
  end
end
