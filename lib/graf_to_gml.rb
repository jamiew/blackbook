require 'nokogiri'

# Recreates the project's historical .graf-to-GML mapping without Processing.
module GrafToGml
  module_function

  def call(graf, artist:, title:)
    points = recording_points(graf)
    raise ArgumentError, 'recording has no points' if points.empty?

    Nokogiri::XML::Builder.new(encoding: 'UTF-8') do |xml|
      xml.GML(spec: '0.1b') do
        xml.tag do
          header(xml, artist, title)
          drawing(xml, points)
        end
      end
    end.to_xml
  end

  def recording_points(graf)
    Nokogiri::XML("<root>#{graf}</root>", &:strict).xpath('/root/recording/pt').map do |point|
      values = %w[x y time].index_with { |axis| point.at_xpath(axis)&.text }
      raise ArgumentError, 'recording point is incomplete' if values.value?(nil)

      values
    end
  rescue Nokogiri::XML::SyntaxError => e
    raise ArgumentError, "invalid .graf recording: #{e.message}"
  end

  def header(xml, artist, title)
    xml.header do
      xml.client do
        xml.name 'Graffiti Analysis'
        xml.version '2.0'
        xml.username artist
      end
      xml.title title
    end
  end

  def drawing(xml, points)
    xml.drawing do
      xml.stroke do
        points.each do |point|
          xml.pt do
            xml.x point['x']
            xml.y point['y']
            xml.z '0'
            xml.time point['time']
          end
        end
      end
    end
  end
end
