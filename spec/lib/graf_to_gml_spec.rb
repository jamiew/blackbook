require 'rails_helper'
require Rails.root.join('lib/graf_to_gml')

RSpec.describe GrafToGml do
  let(:graf) do
    <<~GRAF
      <data><position><x>1</x><y>2</y></position></data>
      <recording>
        <pt><x>0.1</x><y>0.2</y><time>0</time></pt>
        <pt><x>0.3</x><y>0.4</y><time>1.5</time></pt>
      </recording>
    GRAF
  end

  it 'copies x, y, and time into one GML stroke with z at zero' do
    document = Nokogiri::XML(described_class.call(graf, artist: 'SUN7', title: 'Sunset 01'))

    expect(document.xpath('//stroke').size).to eq(1)
    points = document.xpath('//pt').map do |point|
      point.element_children.to_h { |node| [node.name, node.text] }
    end
    expect(points).to eq(
      [
        { 'x' => '0.1', 'y' => '0.2', 'z' => '0', 'time' => '0' },
        { 'x' => '0.3', 'y' => '0.4', 'z' => '0', 'time' => '1.5' }
      ]
    )
    expect(document.at_xpath('//client/username').text).to eq('SUN7')
  end

  it 'rejects incomplete recordings' do
    expect { described_class.call('<recording><pt><x>0.1</x></pt></recording>', artist: 'SUN7', title: 'Broken') }
      .to raise_error(ArgumentError, /incomplete/)
  end
end
